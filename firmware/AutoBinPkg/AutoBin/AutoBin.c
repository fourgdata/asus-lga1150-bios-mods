/** @file
  AutoBin: automatic CPU binning at boot for Aptio IV boards (Haswell / Broadwell).

  On every boot:
    1. Lists every logical processor through EFI_MP_SERVICES_PROTOCOL.
    2. Runs the same integer/memory workload on each one with a time limit and compares
       the checksum with the one the boot processor (BSP) computed.
    3. Works out the best setting the BIOS offers: "Active Processor Cores" (a count,
       cores switched off from the highest one down) and "Hyper-threading" (all or none).
    4. Report mode: saves the result. Apply mode: also writes the Setup variable and
       resets once, so the CPU comes up binned on the next boot.

  It never re-enables anything by itself: once cores are off, they stay off until you
  change the settings in the BIOS menu (or clear CMOS).

  Built twice from this file: AutoBinDxe (DXE driver, inserted into the BIOS) and
  AutoBinApp (UEFI Shell app, run from a USB stick, defines AUTOBIN_APP).

  UNTESTED: this code has not been compiled or run yet. See docs/auto-binning.md.

  SPDX-License-Identifier: MIT
**/

#include "AutoBin.h"

#include <Library/BaseLib.h>
#include <Library/BaseMemoryLib.h>
#include <Library/MemoryAllocationLib.h>
#include <Library/UefiBootServicesTableLib.h>
#include <Library/UefiRuntimeServicesTableLib.h>
#include <Protocol/MpService.h>

#ifdef AUTOBIN_APP
#include <Library/UefiLib.h>
#endif

//
// Defaults. scripts/autobin-config.ps1 patches these bytes in the built .efi, so the block
// must stay a single initialized global. volatile stops the compiler from folding the
// values into the code.
//
// SetupGuid default: the AMI Aptio "Setup" variable GUID EC87D643-EBA4-4BB5-A1E5-3F3E36B20DA9.
//
volatile AUTOBIN_CONFIG  mAutoBinConfig = {
  { 'A', 'U', 'T', 'O', 'B', 'I', 'N', '1' },
  AUTOBIN_CONFIG_VERSION,
  AUTOBIN_FLAG_ENABLED,                                  // report only until configured
  { 0xEC87D643, 0xEBA4, 0x4BB5, { 0xA1, 0xE5, 0x3F, 0x3E, 0x36, 0xB2, 0x0D, 0xA9 } },
  L"Setup",
  AUTOBIN_OFFSET_UNKNOWN,                                // CoresOffset
  AUTOBIN_OFFSET_UNKNOWN,                                // HtOffset
  1,                                                     // HtEnabledValue
  0,                                                     // HtDisabledValue
  0,                                                     // CoresAllValue
  0,                                                     // Reserved
  2000000,                                               // TestIterations
  1000000,                                               // TimeoutUs (1 s)
  0                                                      // SimulateFailMask
};

#define WORK_BUFFER_SIZE  4096

typedef struct {
  UINT32            Iterations;
  volatile UINT8    *Buffer;      // WORK_BUFFER_SIZE bytes, allocated by the BSP
  volatile UINT32   ApicId;
  volatile UINT64   Result;
  volatile UINT32   Done;
} AP_TEST;

/**
  Deterministic integer and memory workload: xorshift, 64-bit multiply and divide,
  rotates, and read-modify-write over a 4 KB buffer. Any core with a fault in these
  units, its L1 cache or its load/store path should end with a different checksum.
**/
STATIC
UINT64
Workload (
  IN UINT32          Iterations,
  IN volatile UINT8  *Buffer
  )
{
  UINT64  X;
  UINT64  Acc;
  UINT32  Index;

  for (Index = 0; Index < WORK_BUFFER_SIZE; Index++) {
    Buffer[Index] = (UINT8)Index;
  }

  X   = 0x9E3779B97F4A7C15ULL;
  Acc = 0;
  for (Index = 0; Index < Iterations; Index++) {
    X   ^= X << 13;
    X   ^= X >> 7;
    X   ^= X << 17;
    Acc += X * (UINT64)(Index | 1);
    Acc ^= X / (UINT64)((Index & 0xFF) + 1);
    Buffer[Index & (WORK_BUFFER_SIZE - 1)] ^= (UINT8)(X >> 24);
    Acc  = (Acc << 5) | (Acc >> 59);
    Acc += Buffer[(Index * 7) & (WORK_BUFFER_SIZE - 1)];
  }

  return Acc;
}

/**
  Runs on each application processor (AP). Must not call boot services.
**/
STATIC
VOID
EFIAPI
ApWorker (
  IN OUT VOID  *Argument
  )
{
  AP_TEST  *Test;
  UINT32   Ebx;

  Test = (AP_TEST *)Argument;
  AsmCpuid (1, NULL, &Ebx, NULL, NULL);
  Test->ApicId = Ebx >> 24;                    // initial APIC ID; 8 bits is enough on Haswell desktop
  Test->Result = Workload (Test->Iterations, Test->Buffer);
  Test->Done   = 1;
}

STATIC
VOID
ReadConfig (
  OUT AUTOBIN_CONFIG  *Config
  )
{
  volatile UINT8  *Source;
  UINT8           *Target;
  UINTN           Index;

  Source = (volatile UINT8 *)&mAutoBinConfig;
  Target = (UINT8 *)Config;
  for (Index = 0; Index < sizeof (AUTOBIN_CONFIG); Index++) {
    Target[Index] = Source[Index];
  }

  Config->SetupName[15] = L'\0';
}

STATIC
BOOLEAN
IsBad (
  IN UINT8  Result
  )
{
  return (BOOLEAN)(Result != AutoBinResultOk && Result != AutoBinResultBsp);
}

STATIC
VOID
SaveLog (
  IN AUTOBIN_LOG  *Log
  )
{
  gRT->SetVariable (
         AUTOBIN_VARIABLE_NAME,
         &gAutoBinVariableGuid,
         EFI_VARIABLE_NON_VOLATILE | EFI_VARIABLE_BOOTSERVICE_ACCESS | EFI_VARIABLE_RUNTIME_ACCESS,
         AUTOBIN_LOG_SIZE (Log->Count),
         Log
         );
}

/**
  How many binning reboots in a row the previous boots already did.
**/
STATIC
UINT8
PreviousApplyCount (
  VOID
  )
{
  AUTOBIN_LOG  *Old;
  UINTN        Size;
  EFI_STATUS   Status;
  UINT8        Count;

  Old = AllocateZeroPool (sizeof (AUTOBIN_LOG));
  if (Old == NULL) {
    return 0;
  }

  Size   = sizeof (AUTOBIN_LOG);
  Status = gRT->GetVariable (AUTOBIN_VARIABLE_NAME, &gAutoBinVariableGuid, NULL, &Size, Old);
  Count  = 0;
  if (!EFI_ERROR (Status) && (Size >= OFFSET_OF (AUTOBIN_LOG, Entries)) &&
      (Old->Signature == AUTOBIN_LOG_SIGNATURE))
  {
    Count = Old->ApplyCount;
  }

  FreePool (Old);
  return Count;
}

EFI_STATUS
AutoBinRun (
  OUT AUTOBIN_LOG  *Log
  )
{
  AUTOBIN_CONFIG             Config;
  EFI_MP_SERVICES_PROTOCOL   *Mp;
  EFI_PROCESSOR_INFORMATION  Info;
  EFI_STATUS                 Status;
  UINTN                      Count;
  UINTN                      Enabled;
  UINTN                      Bsp;
  UINTN                      Index;
  UINT32                     Iterations;
  UINT64                     Expected;
  AP_TEST                    Test;
  volatile UINT8             *Buffer;
  AUTOBIN_ENTRY              *Entry;
  BOOLEAN                    CorePresent[AUTOBIN_MAX_ENTRIES];
  BOOLEAN                    BadThread0[AUTOBIN_MAX_ENTRIES];
  BOOLEAN                    BadThread1[AUTOBIN_MAX_ENTRIES];
  UINTN                      CoresSeen;
  UINTN                      ThreadsPerCore;
  UINTN                      FirstBadAny;
  UINTN                      FirstBadThread0;
  UINTN                      LogicalHtOn;
  UINTN                      LogicalHtOff;
  BOOLEAN                    AnyBad;
  BOOLEAN                    UseHt;
  UINTN                      NewCores;
  BOOLEAN                    NewHt;
  UINTN                      CurCores;
  BOOLEAN                    CurHt;
  UINT8                      *Setup;
  UINTN                      SetupSize;
  UINT32                     SetupAttributes;
  BOOLEAN                    OffsetsUsable;
  UINT8                      CurCoresRaw;

  ZeroMem (Log, sizeof (AUTOBIN_LOG));
  Log->Signature = AUTOBIN_LOG_SIGNATURE;
  Log->Version   = AUTOBIN_LOG_VERSION;

  ReadConfig (&Config);
  if ((CompareMem (Config.Magic, "AUTOBIN1", 8) != 0) || (Config.Version != AUTOBIN_CONFIG_VERSION) ||
      ((Config.Flags & AUTOBIN_FLAG_ENABLED) == 0))
  {
    return EFI_ABORTED;
  }

  Log->ApplyCount = PreviousApplyCount ();

  Status = gBS->LocateProtocol (&gEfiMpServiceProtocolGuid, NULL, (VOID **)&Mp);
  if (EFI_ERROR (Status)) {
    Log->Action = AutoBinActionError;
    SaveLog (Log);
    return Status;
  }

  Mp->GetNumberOfProcessors (Mp, &Count, &Enabled);
  Mp->WhoAmI (Mp, &Bsp);
  if (Count > AUTOBIN_MAX_ENTRIES) {
    Count = AUTOBIN_MAX_ENTRIES;
  }

  Buffer = AllocatePool (WORK_BUFFER_SIZE * 2);
  if (Buffer == NULL) {
    Log->Action = AutoBinActionError;
    SaveLog (Log);
    return EFI_OUT_OF_RESOURCES;
  }

  Iterations = Config.TestIterations;
  if ((Config.Flags & AUTOBIN_FLAG_LONG_TEST) != 0) {
    Iterations *= 16;
  }

  //
  // 1. Reference checksum on the BSP, then the same work on every AP.
  //
  Expected = Workload (Iterations, Buffer);

  ZeroMem (CorePresent, sizeof (CorePresent));
  ZeroMem (BadThread0, sizeof (BadThread0));
  ZeroMem (BadThread1, sizeof (BadThread1));
  CoresSeen      = 0;
  ThreadsPerCore = 1;

  for (Index = 0; Index < Count; Index++) {
    Status = Mp->GetProcessorInfo (Mp, Index, &Info);
    if (EFI_ERROR (Status)) {
      continue;
    }

    Entry              = &Log->Entries[Log->Count++];
    Entry->ProcessorId = (UINT32)Info.ProcessorId;
    Entry->Core        = (UINT8)Info.Location.Core;
    Entry->Thread      = (UINT8)Info.Location.Thread;

    if (Index == Bsp) {
      Entry->Result = AutoBinResultBsp;
    } else if ((Info.StatusFlag & PROCESSOR_HEALTH_STATUS_BIT) == 0) {
      Entry->Result = AutoBinResultUnhealthy;
    } else if ((Info.StatusFlag & PROCESSOR_ENABLED_BIT) == 0) {
      Entry->Result = AutoBinResultDisabled;
    } else {
      ZeroMem ((VOID *)&Test, sizeof (Test));
      Test.Iterations = Iterations;
      Test.Buffer     = Buffer + WORK_BUFFER_SIZE;
      Status          = Mp->StartupThisAP (Mp, ApWorker, Index, NULL, Config.TimeoutUs, (VOID *)&Test, NULL);
      if (Status == EFI_TIMEOUT) {
        Entry->Result = AutoBinResultTimeout;
      } else if (EFI_ERROR (Status) || (Test.Done == 0)) {
        Entry->Result = AutoBinResultStartFailed;
      } else if (Test.Result != Expected) {
        Entry->Result = AutoBinResultWrongResult;
      } else if (Test.ApicId != (Entry->ProcessorId & 0xFF)) {
        Entry->Result = AutoBinResultApicMismatch;
      } else {
        Entry->Result = AutoBinResultOk;
      }
    }

    if ((Index < 32) && ((Config.SimulateFailMask & (1u << Index)) != 0) && (Index != Bsp)) {
      Entry->Result = AutoBinResultSimulated;
    }

    if (Entry->Core < AUTOBIN_MAX_ENTRIES) {
      CorePresent[Entry->Core] = TRUE;
      if (Entry->Core + 1u > CoresSeen) {
        CoresSeen = Entry->Core + 1u;
      }

      if (Entry->Thread + 1u > ThreadsPerCore) {
        ThreadsPerCore = Entry->Thread + 1u;
      }

      if (IsBad (Entry->Result)) {
        if (Entry->Thread == 0) {
          BadThread0[Entry->Core] = TRUE;
        } else {
          BadThread1[Entry->Core] = TRUE;
        }
      }
    }
  }

  FreePool ((VOID *)Buffer);

  //
  // 2. Cores missing from the list (gap in core IDs). Logged always, only used for the
  //    decision with AUTOBIN_FLAG_TRUST_GAPS, because some CPUs number cores with gaps.
  //
  for (Index = 0; Index < CoresSeen && Log->Count < AUTOBIN_MAX_ENTRIES; Index++) {
    if (!CorePresent[Index]) {
      Entry              = &Log->Entries[Log->Count++];
      Entry->ProcessorId = 0xFFFFFFFF;
      Entry->Core        = (UINT8)Index;
      Entry->Thread      = 0xFF;
      Entry->Result      = AutoBinResultMissing;
      if ((Config.Flags & AUTOBIN_FLAG_TRUST_GAPS) != 0) {
        BadThread0[Index] = TRUE;
      }
    }
  }

  //
  // 3. Current settings.
  //
  Setup           = NULL;
  SetupSize       = 0;
  SetupAttributes = 0;
  OffsetsUsable   = FALSE;
  CurCoresRaw     = Config.CoresAllValue;
  CurCores        = CoresSeen;
  CurHt           = (BOOLEAN)(ThreadsPerCore > 1);

  if ((Config.CoresOffset != AUTOBIN_OFFSET_UNKNOWN) && (Config.HtOffset != AUTOBIN_OFFSET_UNKNOWN)) {
    Status = gRT->GetVariable (Config.SetupName, &Config.SetupGuid, NULL, &SetupSize, NULL);
    if (Status == EFI_BUFFER_TOO_SMALL) {
      Setup = AllocatePool (SetupSize);
      if (Setup != NULL) {
        Status = gRT->GetVariable (Config.SetupName, &Config.SetupGuid, &SetupAttributes, &SetupSize, Setup);
        if (!EFI_ERROR (Status) && (Config.CoresOffset < SetupSize) && (Config.HtOffset < SetupSize)) {
          OffsetsUsable = TRUE;
          CurCoresRaw   = Setup[Config.CoresOffset];
          if ((CurCoresRaw != Config.CoresAllValue) && (CurCoresRaw < CurCores)) {
            CurCores = CurCoresRaw;
          }

          CurHt = (BOOLEAN)(Setup[Config.HtOffset] == Config.HtEnabledValue);
        }
      }
    }
  }

  Log->OldCores = (UINT8)CurCores;
  Log->OldHt    = (UINT8)CurHt;

  //
  // 4. Decide. Cores can only be switched off from the highest one down, and
  //    Hyper-Threading only for all cores at once, so compare two options:
  //      HT on:  keep cores below the first core with ANY bad thread
  //      HT off: keep cores below the first core whose thread 0 is bad
  //    and keep the one with more working logical processors. On a tie, keep the one with
  //    more physical cores (4 cores without HT beat 2 cores with HT).
  //
  AnyBad          = FALSE;
  FirstBadAny     = CoresSeen;
  FirstBadThread0 = CoresSeen;
  for (Index = 0; Index < CoresSeen; Index++) {
    if ((BadThread0[Index] || BadThread1[Index]) && (FirstBadAny == CoresSeen)) {
      FirstBadAny = Index;
    }

    if (BadThread0[Index] && (FirstBadThread0 == CoresSeen)) {
      FirstBadThread0 = Index;
    }

    AnyBad = (BOOLEAN)(AnyBad || BadThread0[Index] || BadThread1[Index]);
  }

  if (!AnyBad) {
    Log->Action     = AutoBinActionAllPassed;
    Log->ApplyCount = 0;
    Log->NewCores   = (UINT8)CurCores;
    Log->NewHt      = (UINT8)CurHt;
    goto Done;
  }

  LogicalHtOn  = FirstBadAny * ThreadsPerCore;
  LogicalHtOff = FirstBadThread0;
  if ((FirstBadAny == 0) && (FirstBadThread0 == 0)) {
    Log->Action = AutoBinActionCannotFix;
    goto Done;
  }

  UseHt = (BOOLEAN)((FirstBadAny > 0) &&
                    ((LogicalHtOn > LogicalHtOff) ||
                     ((LogicalHtOn == LogicalHtOff) && (FirstBadAny >= FirstBadThread0))));
  NewCores = UseHt ? FirstBadAny : FirstBadThread0;
  NewHt    = (BOOLEAN)(CurHt && UseHt);
  if (NewCores > CurCores) {
    NewCores = CurCores;          // never re-enable
  }

  Log->NewCores = (UINT8)NewCores;
  Log->NewHt    = (UINT8)NewHt;

  if ((NewCores == CurCores) && (NewHt == CurHt)) {
    Log->Action = AutoBinActionNoChange;
  } else if ((Config.Flags & AUTOBIN_FLAG_APPLY) == 0) {
    Log->Action = AutoBinActionWouldApply;
  } else if (!OffsetsUsable) {
    Log->Action = AutoBinActionNoOffsets;
  } else if (Log->ApplyCount >= AUTOBIN_MAX_APPLY) {
    Log->Action = AutoBinActionGaveUp;
  } else {
    //
    // 5. Apply and reset. Only the two configured bytes change.
    //
    Setup[Config.CoresOffset] = (NewCores == CoresSeen) ? CurCoresRaw : (UINT8)NewCores;
    Setup[Config.HtOffset]    = NewHt ? Config.HtEnabledValue : Config.HtDisabledValue;
    Status                    = gRT->SetVariable (Config.SetupName, &Config.SetupGuid, SetupAttributes, SetupSize, Setup);
    if (EFI_ERROR (Status)) {
      Log->Action = AutoBinActionError;
    } else {
      Log->Action = AutoBinActionApplied;
      Log->ApplyCount++;
      SaveLog (Log);
      gRT->ResetSystem (EfiResetCold, EFI_SUCCESS, 0, NULL);
    }
  }

Done:
  SaveLog (Log);
  if (Setup != NULL) {
    FreePool (Setup);
  }

  return EFI_SUCCESS;
}

#ifdef AUTOBIN_APP

STATIC CONST CHAR16  *mResultNames[] = {
  L"OK", L"OK (runs AutoBin)", L"FAILED self-test", L"disabled", L"HUNG (timeout)",
  L"FAILED to start", L"WRONG result", L"WRONG APIC ID", L"MISSING", L"FAILED (simulated)"
};

STATIC CONST CHAR16  *mActionNames[] = {
  L"All processors passed. Nothing to change.",
  L"Settings written. Resetting.",
  L"Report mode: would set the values above. Enable Apply in the config to do it.",
  L"Core 0 is bad. No BIOS setting can bin around it.",
  L"Already rebooted twice and still failing. Not changing anything again.",
  L"Setup offsets not configured. Run scripts/autobin-config.ps1 first.",
  L"Failures found, but the best setting is already active.",
  L"Error: MP services or Setup variable not available."
};

EFI_STATUS
EFIAPI
AutoBinAppEntry (
  IN EFI_HANDLE        ImageHandle,
  IN EFI_SYSTEM_TABLE  *SystemTable
  )
{
  AUTOBIN_LOG  *Log;
  UINTN        Index;
  EFI_STATUS   Status;

  Log = AllocateZeroPool (sizeof (AUTOBIN_LOG));
  if (Log == NULL) {
    return EFI_OUT_OF_RESOURCES;
  }

  Print (L"AutoBin: testing every logical processor...\n\n");
  Status = AutoBinRun (Log);
  if (Status == EFI_ABORTED) {
    Print (L"AutoBin is disabled in its config block.\n");
    FreePool (Log);
    return Status;
  }

  Print (L"  APIC  Core  Thread  Result\n");
  for (Index = 0; Index < Log->Count; Index++) {
    Print (
      L"  %4u  %4u  %6u  %s\n",
      Log->Entries[Index].ProcessorId,
      Log->Entries[Index].Core,
      Log->Entries[Index].Thread,
      (Log->Entries[Index].Result < ARRAY_SIZE (mResultNames)) ? mResultNames[Log->Entries[Index].Result] : L"?"
      );
  }

  Print (L"\nBefore: %u cores, Hyper-Threading %s\n", Log->OldCores, Log->OldHt ? L"on" : L"off");
  Print (L"Chosen: %u cores, Hyper-Threading %s\n", Log->NewCores, Log->NewHt ? L"on" : L"off");
  Print (L"%s\n", (Log->Action < ARRAY_SIZE (mActionNames)) ? mActionNames[Log->Action] : L"?");

  FreePool (Log);
  return Status;
}

#else

EFI_STATUS
EFIAPI
AutoBinDxeEntry (
  IN EFI_HANDLE        ImageHandle,
  IN EFI_SYSTEM_TABLE  *SystemTable
  )
{
  AUTOBIN_LOG  *Log;

  Log = AllocateZeroPool (sizeof (AUTOBIN_LOG));
  if (Log != NULL) {
    AutoBinRun (Log);
    FreePool (Log);
  }

  //
  // Never block the boot, whatever happened.
  //
  return EFI_SUCCESS;
}

#endif
