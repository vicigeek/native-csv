#!/usr/bin/env bash
# VICIdial Classic CSV reports. The reviewed installer and PHP helpers follow as plain text.
set -euo pipefail
umask 077
if [[ $# == 0 || $1 == --help || $1 == -h ]]; then
    cat <<'HELP'
Native CSV for VICIdial Export Calls Report and Export Leads Report
Requires Bash, PHP CLI and web PHP 8.2+, GNU file tools and flock.
Use only on a matching installation. If a source check fails, stop and review it.

Run in Bash with the appropriate paths for your server:
  VICI=/srv/www/htdocs/vicidial
  WORK=/srv/www/csv-backup-$(date +%Y%m%d-%H%M%S)
  echo "$WORK"
  bash native-csv.sh stage "$VICI" "$WORK"

Save that exact WORK path. Review the differences in "$WORK/original" and
"$WORK/csv" before publication. Keep the backup outside the web root.
  bash native-csv.sh publish "$VICI" "$WORK"
  bash native-csv.sh verify "$VICI" "$WORK"

Rollback only if required, with the same backup path:
  bash native-csv.sh rollback "$VICI" "$WORK"

Staging creates a private backup and prepares the files. Only publish
and rollback replace the live reports. No database or network access is needed.
HELP
    exit 0
fi
if [[ $# != 3 || ! $1 =~ ^(stage|publish|verify|rollback)$ ]]; then
    echo 'Usage: bash native-csv.sh stage|publish|verify|rollback VICI_DIR PRIVATE_RELEASE_DIR' >&2
    exit 2
fi
bundle=$(mktemp -d /tmp/vici-report-kit.XXXXXXXXXX)
cleanup_csv_kit() {
    local f
    for f in release.sh prepare.php format.php test.php SHA256SUMS; do
        if [[ -f "$bundle/$f" ]]; then unlink "$bundle/$f"; fi
    done
    rmdir "$bundle"
}
trap cleanup_csv_kit EXIT
cat > "$bundle/release.sh" <<'END_VICI_87'
#!/usr/bin/env bash
# Manage just the two reviewed native report files. Run from a private directory.
set -euo pipefail
umask 077
fail() { printf '%s\n' "$*" >&2; exit 1; }
[[ $# == 3 ]] || fail 'Usage: bash release.sh stage|publish|verify|rollback VICI_DIR PRIVATE_RELEASE_DIR'
action=$1
kit=$(cd "$(dirname "$0")" && pwd -P)
[[ -d "$2" && ! -L "$2" && ! -L "$3" ]] || fail 'Use physical directories'
site=$(realpath -e -- "$2")
root=$(dirname "$site")
work=$(realpath -m -- "$3")
parent=$(dirname "$work")
[[ "$root" != / && -d "$parent" && "$work/" != "$root/"* && "$kit/" != "$root/"* ]] ||
    fail 'Keep the kit and private release outside the web root'
[[ "$(stat -c %d "$site")" == "$(stat -c %d "$parent")" ]] || fail 'Stage on the web filesystem'
[[ "$(stat -c %u "$parent")" == "$EUID" && -z "$(find "$parent" -maxdepth 0 -perm /022 -print)" ]] ||
    fail 'Use a private staging parent owned by the operator'
files=(call_report_export.php lead_report_export.php)
php -r 'exit(PHP_VERSION_ID >= 80200 ? 0 : 1);' || fail 'PHP 8.2 or newer required'
for f in "${files[@]}"; do
    [[ -f "$site/$f" && ! -L "$site/$f" && "$(stat -c %h "$site/$f")" == 1 ]] ||
        fail "Expected a regular file with one link: $f"
done
if [[ $action == stage ]]; then
    [[ ! -e "$work" ]] || fail 'Stage into a new directory'
    php "$kit/test.php" "$site"
    mkdir -m 0700 -- "$work"
fi
[[ -d "$work" && "$(stat -c '%u:%a' "$work")" == "$EUID:700" ]] || fail 'Expected a private release directory'
exec 9<"$work"
flock -n 9 || fail 'Release in use'
if [[ $action == stage ]]; then
    printf '%s\n' "$site" > "$work/target"
    mkdir "$work/original"
    for f in "${files[@]}"; do
        cp -p -- "$site/$f" "$work/original/$f"
        cmp -- "$site/$f" "$work/original/$f"
    done
    php "$kit/prepare.php" "$work/original" "$work/csv"
    for dir in original csv; do
        (cd "$work/$dir"; sha256sum "${files[@]}") > "$work/$dir.sha256"
    done
fi
[[ "$(cat "$work/target")" == "$site" ]] || fail 'This backup belongs to another site'
for dir in original csv; do
    (cd "$work/$dir"; sha256sum -c --quiet "$work/$dir.sha256")
    for f in "${files[@]}"; do php -l "$work/$dir/$f" >/dev/null; done
done
php "$kit/test.php" "$work/original" >/dev/null
matches() {
    cmp -s -- "$site/$1" "$work/$2/$1" &&
        [[ "$(stat -c '%u:%g:%a' "$site/$1")" == "$(stat -c '%u:%g:%a' "$work/original/$1")" ]]
}
case "$action" in
    stage) from=original ;;
    verify) from=csv ;;
    publish) from=original; to=csv ;;
    rollback) from=csv; to=original ;;
    *) fail 'Unknown action' ;;
esac
for f in "${files[@]}"; do
    if [[ "$action" == rollback ]] && matches "$f" original; then continue; fi
    matches "$f" "$from" || fail "Live file changed: $f. Stop and review."
done
if [[ "$action" == stage || "$action" == verify ]]; then
    printf 'PASS %s. Both files, permission modes and private copies verified.\n' "$action"
    exit 0
fi

# Prepare under a private parent. Each rename replaces one complete file.
swap=$(mktemp -d "$work/swap.XXXXXXXX")
for f in "${files[@]}"; do
    cp -p -- "$work/original/$f" "$swap/$f"
    cat "$work/$to/$f" > "$swap/$f"
    cmp -- "$swap/$f" "$work/$to/$f"
done
for f in "${files[@]}"; do
    if ! matches "$f" "$to"; then
        matches "$f" "$from" || fail "Drift before replacement: $f. Inspect and roll back."
        mv -T -- "$swap/$f" "$site/$f"
    else
        unlink "$swap/$f"
    fi
    matches "$f" "$to" || fail "Verification failed for $f. Inspect and roll back."
done
rmdir "$swap"
printf 'PASS %s. Both native reports verified.\n' "$action"
END_VICI_87
cat > "$bundle/prepare.php" <<'END_VICI_87'
<?php
declare(strict_types=1);

// Offline builder. Only the two resulting native reports belong in an installation.
if (PHP_SAPI !== 'cli') exit(1);

const REPORT_SOURCES = [
    'call_report_export.php' => '2c6085ffed89eca74f3dc3cc7a6743eb9e0e6f572ef7e2f0cbbbb30a65536201',
    'lead_report_export.php' => '3acd76a67be9c1ae82b33487b73e0912c84d424e8576a91ff0f938e82d4a4a87',
];
const SELECTOR_SOURCES = [
    'call_report_export.php' => '51732a8ea038e68a8364cf0397341bda195b54ee955777630d06d1bd9a2242d2',
    'lead_report_export.php' => 'd10b60653788a760ab43829f4fab041320559be914f624aab2ecdd4de3bf41bf',
];

function alternateCalls(string $source): string
{
    // Use the individual values before their native pipe separators become ambiguous.
    $parts = [
        'fields' => [
            '$export_fieldsDATA = "$row[38]|$LASTcall_date|";',
            '$export_fieldsDATA = $reportCsv ? "$row[38]\t$LASTcall_date" : "$row[38]|$LASTcall_date|";',
            2,
        ],
        'outbound and inbound rows' => [
            '$export_rows[$k] = "$ALTcall_date|$row[1]|$row[2]|$row[5]|$row[6]|$row[7]|$row[13]|$row[15]|$row[30]|$export_fieldsDATA";',
            '$export_rows[$k] = $reportCsv ? "$ALTcall_date\t$row[1]\t$row[2]\t$row[5]\t$row[6]\t$row[7]\t$row[13]\t$row[15]\t$row[30]\t$export_fieldsDATA" : "$ALTcall_date|$row[1]|$row[2]|$row[5]|$row[6]|$row[7]|$row[13]|$row[15]|$row[30]|$export_fieldsDATA";',
            2,
        ],
        'alternate header' => [
            'echo "call_date|phone_number_dialed|status|campaign_id|vendor_lead_code|source_id|first_name|last_name|length_in_sec$EFheader$RFheader$EXheader$NFheader$IVRheader$CFheader\r\n";',
            'if ($reportCsv) { $writeReportLine("call_date\tphone_number_dialed\tstatus\tcampaign_id\tvendor_lead_code\tsource_id\tfirst_name\tlast_name\tlength_in_sec\tcalled_count\tlast_local_call_time$RFheader\tcaller_code$NFheader$IVRheader$CFheader"); } else { echo "call_date|phone_number_dialed|status|campaign_id|vendor_lead_code|source_id|first_name|last_name|length_in_sec$EFheader$RFheader$EXheader$NFheader$IVRheader$CFheader\r\n"; }',
            1,
        ],
        'IVR header' => ['$IVRheader = "|ivr_path";', 'if (!$reportCsv) $IVRheader = "|ivr_path";', 1],
        'IVR field' => ['$ivr_data =	"|$ivr_path";', 'if (!$reportCsv) $ivr_data = "|$ivr_path";', 1],
        'alternate rows' => [
            'echo "$export_rows[$i]$rec_data$extended_data$notes_data$ivr_data$custom_data\r\n";',
            'if ($reportCsv) { $writeReportLine("$export_rows[$i]$rec_data\t$extended_data$notes_data$ivr_data$custom_data"); } else { echo "$export_rows[$i]$rec_data$extended_data$notes_data$ivr_data$custom_data\r\n"; }',
            1,
        ],
        'second alternate header' => [
            'echo $call_export_report_ALTERNATE_2_header;',
            'if ($reportCsv) { $writeReportLine("address3\tfirst_name\tlast_name\tphone_number\taddress2\tstatus_name\tcall_date"); } else { echo $call_export_report_ALTERNATE_2_header; }',
            1,
        ],
        'second alternate rows' => ['echo "$export_rows[$i]\r\n";', '$writeReportLine("$export_rows[$i]\r\n");', 1],
    ];
    foreach ($parts as $name => [$old, $new, $expected]) {
        $source = str_replace($old, $new, $source, $count);
        if ($count !== $expected) throw new RuntimeException("Unexpected $name in call report");
    }
    return $source;
}

function prepareReport(string $file, string $bytes): string
{
    $digest = hash('sha256', $bytes);
    $upgrade = $digest === (SELECTOR_SOURCES[$file] ?? null);
    if (!$upgrade && $digest !== (REPORT_SOURCES[$file] ?? null)) {
        throw new RuntimeException("Review the changed source before rebuilding $file");
    }
    $call = $file === 'call_report_export.php';
    $prefix = $call ? 'EXPORT_CALL_REPORT_' : 'EXPORT_LEAD_REPORT_';
    $eol = str_contains($bytes, "\r\n") ? "\r\n" : "\n";
    $source = str_replace("\r\n", "\n", $bytes);
    if ($upgrade) {
        $choice = strpos($source, '    echo \'<label for="download_format">');
        $header = strpos($source, "\techo \"<B>\"._QXZ(\"Header Row\")");
        if ($choice === false || $header === false || $header <= $choice) throw new RuntimeException('Missing format choice');
        $source = substr_replace($source, '', $choice, $header - $choice);
    }
    $begin = $upgrade ? '// This block is embedded inside' : '$TXTfilename = "' . $prefix . '$FILE_TIME.txt";';
    $last = $upgrade ? "\t\t};" : "\t\tflush();";
    $start = strpos($source, "\t\t" . $begin);
    if ($start === false) throw new RuntimeException('Missing download start');
    $end = strpos($source, $last, $start);
    if ($end === false) throw new RuntimeException('Missing download block');
    $block = file_get_contents(__DIR__ . '/format.php');
    if (!$block || !str_starts_with($block, "<?php\n")) throw new RuntimeException('Missing format helper');
    [$mode, $block] = explode('// BEGIN DOWNLOAD', substr($block, 6), 2);
    $block = str_replace('__REPORT_PREFIX__', $prefix, trim($block));
    $block = preg_replace('/^(?=.)/m', "\t\t", $block);
    $source = substr_replace($source, $block, $start, $end + strlen($last) - $start);

    $anchor = 'if ($run_export > 0)';
    $source = str_replace($anchor, trim($mode) . "\n" . $anchor, $source, $count);
    if ($count !== 1) throw new RuntimeException("Missing export branch in $file");
    if ($call) $source = alternateCalls($source);

    // Replace the standard and extended header and final row emitters.
    if ($upgrade) return str_replace("\n", $eol, $source);
    $header = preg_quote('call_date\tphone_number_dialed\t', '/');
    $row = preg_quote($call ? '$export_rows[$i]$ex_list_name' : '$RAW_EXPORT[', '/');
    $source = preg_replace_callback(
        '/^(\t+)echo ("(?:' . $header . '|' . $row . ').*");$/m',
        static fn(array $m): string => $m[1] . '$writeReportLine(' . $m[2] . ');',
        $source, -1, $count
    );
    if ($count !== ($call ? 2 : 3)) throw new RuntimeException("Unexpected row emitters in $file");

    return str_replace("\n", $eol, $source);
}

function prepareReports(string $native, string $out): void
{
    $root = is_file(dirname(__DIR__) . '/AGENTS.md') ? dirname(__DIR__) : __DIR__;
    $parent = realpath(dirname($out));
    $input = realpath($native);
    if (!$parent || !$input || !is_dir($input) || file_exists($out) || is_link($out) ||
        str_starts_with($parent . '/', $root . '/') || str_starts_with($parent . '/', $input . '/')) {
        throw new RuntimeException('Supply an existing source directory and a new, external output directory');
    }
    $reports = [];
    foreach (REPORT_SOURCES as $name => $expected) {
        $path = $input . '/' . $name;
        if (is_link($path) || !is_file($path)) throw new RuntimeException("Missing regular file $name");
        $reports[$name] = prepareReport($name, file_get_contents($path));
    }
    umask(0077);
    if (!mkdir($out, 0700)) throw new RuntimeException('Cannot create output directory');
    foreach ($reports as $name => $text) {
        if (file_put_contents("$out/$name", $text) !== strlen($text)) throw new RuntimeException("Cannot write $name");
    }
}

if (realpath($_SERVER['SCRIPT_FILENAME']) === __FILE__) {
    try {
        if ($argc !== 3) throw new RuntimeException('Usage: php prepare.php NATIVE_DIR NEW_EXTERNAL_DIR');
        prepareReports($argv[1], $argv[2]);
    } catch (Throwable $e) {
        fwrite(STDERR, $e->getMessage() . "\n");
        exit(1);
    }
}
END_VICI_87
cat > "$bundle/format.php" <<'END_VICI_87'
<?php
// The normal form and older report URLs produce CSV. An integration can opt into TXT.
$reportCsv = empty($DB) && ($_GET['download_format'] ?? $_POST['download_format'] ?? 'csv') !== 'txt';
// BEGIN DOWNLOAD
$reportStream = $reportCsv ? fopen('php://output', 'wb') : null;
if ($reportStream === false) {
    throw new RuntimeException('Cannot open report output');
}
$TXTfilename = "__REPORT_PREFIX__" . $FILE_TIME . ($reportCsv ? '.csv' : '.txt');
header($reportCsv ? 'Content-Type: text/csv; charset=UTF-8' : 'Content-type: application/octet-stream');
header('Content-Disposition: attachment; filename="' . $TXTfilename . '"');
header('Expires: 0');
header($reportCsv ? 'Cache-Control: private, no-store' : 'Cache-Control: must-revalidate, post-check=0, pre-check=0');
header($reportCsv ? 'Pragma: no-cache' : 'Pragma: public');
if (ob_get_level()) ob_clean();
flush();
if ($reportCsv) fwrite($reportStream, "\xEF\xBB\xBF");

$writeReportLine = static function (string $line) use ($reportStream): void {
    if ($reportStream === null) {
        echo $line;
        return;
    }
    // Native reports have already masked, filtered and assembled this tab-separated record.
    $cells = explode("\t", str_ends_with($line, "\r\n") ? substr($line, 0, -2) : $line);
    foreach ($cells as $i => $text) {
        if (preg_match('/^[\x00-\x20]*[=+@\-\t\r\n]/', $text) && !preg_match('/^-?[0-9]+(?:\.[0-9]+)?\z/', $text)) {
            $cells[$i] = "'" . $text;
        }
    }
    if (fputcsv($reportStream, $cells, ',', '"', '', "\r\n") === false) {
        throw new RuntimeException('Cannot write report row');
    }
};
END_VICI_87
cat > "$bundle/test.php" <<'END_VICI_87'
<?php
declare(strict_types=1);
require __DIR__ . '/prepare.php';

function checkResult(bool $condition, string $label): void
{
    if (!$condition) throw new RuntimeException($label);
}

function formatRecord(array $get, array $post, string $layout, string $line, bool $debug = false): array
{
    $_GET = $get;
    $_POST = $post;
    $FILE_TIME = 'test';
    $DB = $debug;
    $export_fields = $layout;
    ob_start();
    require __DIR__ . '/format.php';
    $writeReportLine($line);
    return [$TXTfilename, ob_get_clean()];
}

$cells = ['0007', 'Zoë', 'Smith, Jane', 'two "quotes"', 'path\\', "line\r\nbreak", '-5.00', '=1+2', ' @test', ''];
$line = implode("\t", $cells) . "\r\n";
$csv = ['download_format' => 'csv'];
foreach ([[[], []], [$csv, []], [[], $csv]] as [$get, $post]) {
    foreach (['STANDARD', 'EXTENDED', 'EXTENDED_2', 'EXTENDED_3', 'EXTENDED_4', 'ALTERNATE_1', 'ALTERNATE_2'] as $layout) {
        [$name, $body] = formatRecord($get, $post, $layout, $line);
        checkResult(str_ends_with($name, '.csv'), 'CSV extension');
        checkResult(str_starts_with($body, "\xEF\xBB\xBF") && str_ends_with($body, "\r\n"), 'CSV framing');
        $expected = $cells;
        $expected[7] = "'=1+2";
        $expected[8] = "' @test";
        checkResult(str_getcsv(substr($body, 3, -2), ',', '"', '') === $expected, 'CSV cell values');
    }
}
foreach ([
    [['download_format' => 'txt'], 'STANDARD', false],
    [['download_format' => 'txt'], 'ALTERNATE_1', false],
    [['download_format' => 'txt'], 'ALTERNATE_2', false],
    [$csv, 'STANDARD', true],
] as [$request, $layout, $debug]) {
    [$name, $body] = formatRecord($request, [], $layout, $line, $debug);
    checkResult(str_ends_with($name, '.txt') && $body === $line, 'Original TXT bytes');
}
foreach (REPORT_SOURCES as $file => $digest) {
    try {
        prepareReport($file, 'changed');
        throw new LogicException('Accepted unreviewed source');
    } catch (RuntimeException $error) {
        checkResult(str_starts_with($error->getMessage(), 'Review'), 'Drift rejection');
    }
    if ($argc === 2) {
        $source = file_get_contents($argv[1] . '/' . $file);
        $new = prepareReport($file, $source);
        checkResult(!str_contains($new, 'name="download_format"'), 'No format choice required');
        checkResult(str_contains($new, '$reportCsv = empty($DB)'), 'Default mode initialized');
        checkResult(!str_contains($new, '__REPORT_PREFIX__'), 'Resolved filename');
        checkResult(str_contains($new, "\r\n") === str_contains($source, "\r\n"), 'Original line endings');
    }
}
echo "PASS CSV framing, records, alternate layouts, legacy bytes and source checks\n";
END_VICI_87
cat > "$bundle/SHA256SUMS" <<'END_VICI_87'
8deb0fb75cedfc24aa87ab3dbdc3550d49550bc103691330b52e69bb30d92528  release.sh
edc2c93c56b509d1e99a23b74eb7143f400a49a7f618104d7db48ca1c75aa6ec  prepare.php
b46d236c5170a16d8231d6c3903dfb208635a9a9f8ba399d3425768b94f3d9a5  format.php
08edd7389f5aac4918a016515e8179a934b334533d27d284713f8b8f1410bcef  test.php
END_VICI_87
(cd "$bundle"; sha256sum --check --quiet SHA256SUMS)
bash "$bundle/release.sh" "$@"
