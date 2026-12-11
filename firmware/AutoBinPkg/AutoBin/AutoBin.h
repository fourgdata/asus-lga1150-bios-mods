/** @file
  AutoBin: automatic CPU binning at boot for Aptio IV boards (Haswell / Broadwell).

  Shared definitions. The binary layout of AUTOBIN_CONFIG and AUTOBIN_LOG is also read and
  written by scripts/autobin-config.ps1 and scripts/autobin-log.ps1, so change all three
  together.

  UNTESTED: this code has not been compiled or run yet. See docs/auto-binning.md.

  SPDX-License-Identifier: MIT
**/

#ifndef AUTOBIN_H_
#define AUTOBIN_H_

#include <Uefi.h>

//
// Config block, patched into the built .efi by scripts/autobin-config.ps1.
// Found in the binary by its 8-byte magic "AUTOBIN1".
//
#define AUTOBIN_CONFIG_VERSION      1

#define AUTOBIN_FLAG_ENABLED        BIT0   // run at all
#define AUTOBIN_FLAG_APPLY          BIT1   // write Setup and reboot (otherwise report only)
#define AUTOBIN_FLAG_LONG_TEST      BIT2   // 16x more test iterations
#define AUTOBIN_FLAG_TRUST_GAPS     BIT3   // treat a gap in core IDs as a dead core

#define AUTOBIN_OFFSET_UNKNOWN      0xFFFF

#pragma pack(1)
typedef struct {
  CHAR8       Magic[8];           // 0x00 "AUTOBIN1" (no terminator)
  UINT32      Version;            // 0x08
  UINT32      Flags;              // 0x0C AUTOBIN_FLAG_*
  EFI_GUID    SetupGuid;          // 0x10 GUID of the BIOS settings variable
  CHAR16      SetupName[16];      // 0x20 its name, usually L"Setup"
  UINT16      CoresOffset;        // 0x40 byte offset of "Active Processor Cores" (from IFRExtractor)
  UINT16      HtOffset;           // 0x42 byte offset of "Hyper-threading"
  UINT8       HtEnabledValue;     // 0x44 usually 1
  UINT8       HtDisabledValue;    // 0x45 usually 0
  UINT8       CoresAllValue;      // 0x46 value meaning "All", usually 0
  UINT8       Reserved;           // 0x47
  UINT32      TestIterations;     // 0x48 workload iterations per logical processor
  UINT32      TimeoutUs;          // 0x4C per-processor time limit
  UINT32      SimulateFailMask;   // 0x50 testing only: processors 0-31 to report as failed
} AUTOBIN_CONFIG;                 // 0x54 bytes
#pragma pack()

//
// Result log, saved as the NV+BS+RT variable L"AutoBin" so Windows can read it.
//
#define AUTOBIN_LOG_SIGNATURE       SIGNATURE_32 ('A', 'B', 'L', 'G')
#define AUTOBIN_LOG_VERSION         1
#define AUTOBIN_MAX_ENTRIES         64
#define AUTOBIN_MAX_APPLY           2      // give up after this many binning reboots in a row

typedef enum {
  AutoBinActionAllPassed    = 0,   // every processor passed, nothing changed
  AutoBinActionApplied      = 1,   // settings written, system reset
  AutoBinActionWouldApply   = 2,   // report-only mode: this is what it would set
  AutoBinActionCannotFix    = 3,   // core 0 is bad: no setting can help
  AutoBinActionGaveUp       = 4,   // already rebooted AUTOBIN_MAX_APPLY times, still failing
  AutoBinActionNoOffsets    = 5,   // Setup offsets not configured, can't apply
  AutoBinActionNoChange     = 6,   // failures found, but the best setting is already active
  AutoBinActionError        = 7    // MP services or Setup variable not available
} AUTOBIN_ACTION;

typedef enum {
  AutoBinResultOk           = 0,
  AutoBinResultBsp          = 1,   // the processor running AutoBin itself
  AutoBinResultUnhealthy    = 2,   // firmware reports a failed built-in self-test
  AutoBinResultDisabled     = 3,   // firmware has it disabled
  AutoBinResultTimeout      = 4,   // didn't finish the test in time (hung)
  AutoBinResultStartFailed  = 5,   // couldn't be started
  AutoBinResultWrongResult  = 6,   // finished with a wrong checksum
  AutoBinResultApicMismatch = 7,   // answered with the wrong APIC ID
  AutoBinResultMissing      = 8,   // core ID gap: core not reported at all
  AutoBinResultSimulated    = 9    // forced to fail by SimulateFailMask
} AUTOBIN_RESULT;

#pragma pack(1)
typedef struct {
  UINT32    ProcessorId;    // APIC ID
  UINT8     Core;
  UINT8     Thread;         // 0xFF for a missing core
  UINT8     Result;         // AUTOBIN_RESULT
  UINT8     Reserved;
} AUTOBIN_ENTRY;

typedef struct {
  UINT32          Signature;      // 0x00 'ABLG'
  UINT16          Version;        // 0x04
  UINT16          Count;          // 0x06 number of entries
  UINT8           ApplyCount;     // 0x08 binning reboots in a row
  UINT8           Action;         // 0x09 AUTOBIN_ACTION
  UINT8           OldCores;       // 0x0A active cores before (count)
  UINT8           OldHt;          // 0x0B Hyper-Threading before (1 = on)
  UINT8           NewCores;       // 0x0C active cores chosen (count)
  UINT8           NewHt;          // 0x0D Hyper-Threading chosen
  UINT16          Reserved;       // 0x0E
  AUTOBIN_ENTRY   Entries[AUTOBIN_MAX_ENTRIES];   // 0x10
} AUTOBIN_LOG;
#pragma pack()

#define AUTOBIN_LOG_SIZE(Count)  (OFFSET_OF (AUTOBIN_LOG, Entries) + (Count) * sizeof (AUTOBIN_ENTRY))

#define AUTOBIN_VARIABLE_NAME  L"AutoBin"

extern EFI_GUID  gAutoBinVariableGuid;

/**
  Tests every logical processor, decides the binning, saves the log and, if configured,
  writes the BIOS settings and resets the system (in which case it doesn't return).

  @param[out] Log   Filled with the results.
**/
EFI_STATUS
AutoBinRun (
  OUT AUTOBIN_LOG  *Log
  );

#endif
