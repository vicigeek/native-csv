# Native CSV for VICIdial

Add direct CSV downloads to the Classic Export Calls Report and Export Leads Report. Follow an isolated terminal rehearsal from checksum to rollback.

[Terminal walkthrough](https://vicigeek.com/tools/native-csv) · [Download native-csv.sh](https://raw.githubusercontent.com/vicigeek/native-csv/main/native-csv.sh) · [Script on GitHub](https://github.com/vicigeek/native-csv/blob/main/native-csv.sh)

Reviewed 2026-12-26

## Download in a terminal

From an empty private directory, download the self-contained shell script. It runs directly without ZIP extraction. Verify the checksum in step 1 before running it.

```bash
wget --no-clobber https://raw.githubusercontent.com/vicigeek/native-csv/main/native-csv.sh
```

SHA-256 of the reviewed download

```text
a586f358f6274e2ade94230c5819711eaf325ca11ecbe3e4fdc8118a8c3b441b
```

## Requirements

- Use a test copy of VICIdial Classic and a private directory for native-csv.sh. Keep the same Bash session for all steps.
- Use PHP 8.2 or later for both the command line and the web server. The installer also uses GNU file tools and flock.
- Use matching copies of call_report_export.php and lead_report_export.php. Changes or newer report versions can fail the source check.
- Choose a new backup directory outside the web root and on the same filesystem. Its parent must already exist, belong to the operator and prevent group or public writes.

## Rehearsal

### 1. Check the script

Download native-csv.sh into a private directory, then verify its SHA-256 and preview the help.

```bash
printf '%s  native-csv.sh\n' \
  a586f358f6274e2ade94230c5819711eaf325ca11ecbe3e4fdc8118a8c3b441b |
  sha256sum --check &&
  bash native-csv.sh --help | sed -n '1,3p'
```

**Recorded output**

```text
native-csv.sh: OK
Native CSV for VICIdial Export Calls Report and Export Leads Report
Requires Bash, PHP CLI and web PHP 8.2+, GNU file tools and flock.
Use only on a matching installation. If a source check fails, stop and review it.
```

The checksum must say OK. If it fails, download the reviewed copy again and check it before running Bash.

[View this step on VICIgeek](https://vicigeek.com/tools/native-csv#inspect)

### 2. Back up and prepare

Set VICI to the directory with both test reports. Stage them into a new private WORK directory.

```bash
VICI=/srv/www/htdocs/vicidial
WORK=/srv/www/csv-backup-$(date -u +%Y%m%d-%H%M%S)
printf '%s\n' "$WORK"
bash native-csv.sh stage "$VICI" "$WORK"
```

**Recorded output**

```text
/srv/www/csv-backup-20261226-170226
PASS CSV framing, records, alternate layouts, legacy bytes and source checks
PASS stage. Both files, permission modes and private copies verified.
```

Save both exact paths and reuse them for the remaining commands. Stop and review your report files if the source check fails.

[View this step on VICIgeek](https://vicigeek.com/tools/native-csv#stage)

### 3. Review the backup and changes

Confirm the installed files match their backups and that the staged copies differ. Replace --brief with -u in the same command to review the full changes.

```bash
(
  set -e
  cd "$WORK"
  for report in call_report_export.php lead_report_export.php; do
    cmp "$VICI/$report" "original/$report"
    printf '%s matches its backup\n' "$report"
    diff --brief "original/$report" "csv/$report" ||
      test "$?" -eq 1
  done
)
```

**Recorded output**

```text
call_report_export.php matches its backup
Files original/call_report_export.php and csv/call_report_export.php differ
lead_report_export.php matches its backup
Files original/lead_report_export.php and csv/lead_report_export.php differ
```

Each report should match its backup and differ from its staged copy. Review any unexpected result before applying the replacements.

[View this step on VICIgeek](https://vicigeek.com/tools/native-csv#compare)

### 4. Apply to the test copy

Use publish to replace the two reports in VICI with the reviewed files from WORK.

**Changes the report files. Run this on a test copy for the rehearsal.**

```bash
bash native-csv.sh publish "$VICI" "$WORK"
```

**Recorded output**

```text
PASS publish. Both native reports verified.
```

Wait for PASS publish. If publication fails, inspect both test reports and use the same WORK path for recovery.

[View this step on VICIgeek](https://vicigeek.com/tools/native-csv#apply)

### 5. Verify both installed reports

Check the installed files, their permissions and the private backup.

```bash
bash native-csv.sh verify "$VICI" "$WORK"
```

**Recorded output**

```text
PASS verify. Both files, permission modes and private copies verified.
```

PASS verify confirms the files match the staged versions. Test both browser downloads with authorized records. Investigate any unexpected result before wider use.

[View this step on VICIgeek](https://vicigeek.com/tools/native-csv#verify)

### 6. Restore the original reports

Rehearse recovery with the exact WORK path used for staging. Rollback restores the two PHP files from the private backup.

**Changes the report files. Run this on a test copy for the rehearsal.**

```bash
bash native-csv.sh rollback "$VICI" "$WORK" &&
(
  set -e
  for report in call_report_export.php lead_report_export.php; do
    cmp "$VICI/$report" "$WORK/original/$report"
    printf '%s matches its original backup\n' "$report"
  done
)
```

**Recorded output**

```text
PASS rollback. Both native reports verified.
call_report_export.php matches its original backup
lead_report_export.php matches its original backup
```

Both comparisons should confirm the original files were restored. If rollback detects an unexpected change, inspect it before overwriting anything.

[View this step on VICIgeek](https://vicigeek.com/tools/native-csv#rollback)

## Compatibility and rollout checks

- Try both forms with a small authorized test list. Export Calls returns one row per matching call. Export Leads returns the latest matching call per lead.
- Saved links and scheduled jobs default to CSV. Pass download_format=txt explicitly if an existing job requires the legacy text format.
- Import phone numbers and IDs as text in spreadsheets to preserve leading zeros. In raw CSV a phone number starting with + gets a leading apostrophe.
- If Custom Fields is enabled, compare the number of headers and values. Several values may share the single custom_fields heading.
- If you customized the ALTERNATE_2 header in Export Calls, check the column names. The CSV version provides its own seven names.

## Evidence

Captured in a network-isolated shell using PHP CLI 8.5.4 and disposable copies of the December 26, 2026 VICIdial report files. The same file checks passed on the December 19 snapshot. The captures cover file preparation, the installer’s synthetic CSV checks, replacement and recovery. Check actual report downloads on your test installation.

## Upstream reports

The installer works with existing VICIdial Classic reports. The [upstream snapshots](https://www.vicidial.org/svn_trunk_nightly/) supplied the report files used for the rehearsal. The reviewed Export Calls and Export Leads files credit Matt Florell, list AGPLv2 in their headers and retain those notices after the change. This repository includes the installer and the rehearsal guide.
