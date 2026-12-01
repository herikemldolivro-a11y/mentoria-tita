$ErrorActionPreference = "Stop"
$LF = [string][char]10
$CRLF = ([string][char]13) + $LF

function Fail([string]$Message) {
  Write-Host $Message -ForegroundColor Red
  Write-Host "Nenhum arquivo foi alterado." -ForegroundColor Yellow
  throw $Message
}
function ReplaceOnce([string]$Text, [string]$Anchor, [string]$Replacement, [string]$Label) {
  $count = 0; $at = 0
  while (($i = $Text.IndexOf($Anchor, $at, [StringComparison]::Ordinal)) -ge 0) {
    $count++; $at = $i + $Anchor.Length
  }
  if ($count -ne 1) { Fail "Falha em '$Label': encontrei $count ancoras; esperava 1." }
  return $Text.Replace($Anchor, $Replacement)
}

$root = (Get-Location).Path
$libPath = Join-Path $root "lib\principal-calendar-system.ts"
$calPath = Join-Path $root "components\principal-calendar.tsx"
if (!(Test-Path $libPath) -or !(Test-Path $calPath)) {
  Fail "Abra o PowerShell na raiz mentoria-tita. Os arquivos do calendario nao foram encontrados."
}

$libOriginal = [IO.File]::ReadAllText($libPath)
$calOriginal = [IO.File]::ReadAllText($calPath)
$libNL = if ($libOriginal.Contains($CRLF)) { $CRLF } else { $LF }
$calNL = if ($calOriginal.Contains($CRLF)) { $CRLF } else { $LF }
$lib = $libOriginal.Replace($CRLF,$LF)
$cal = $calOriginal.Replace($CRLF,$LF)

# A) Contrato do feed retornado pelo Supabase.
if ($lib -notmatch 'export type DesafioTitaCalendarEntry\s*=') {
  $anchor = "export type PrincipalCalendarHub = {"
  if ($lib.IndexOf($anchor) -lt 0 -or $lib.IndexOf($anchor) -ne $lib.LastIndexOf($anchor)) { Fail "Nao localizei PrincipalCalendarHub de forma unica." }
  $types = @'
export type DesafioTitaCalendarEntry = {
  day_no: number;
  scheduled_for: string;
  completed: boolean;
  completed_at: string | null;
  card_count?: number;
};

export type DesafioTitaCalendar = {
  reviews: DesafioTitaCalendarEntry[];
  notebooks: DesafioTitaCalendarEntry[];
};

'@
  $lib = ReplaceOnce $lib $anchor ($types + $anchor) "tipos do Desafio"
}
$hm = [regex]::Match($lib,'(?s)export type PrincipalCalendarHub\s*=\s*\{.*?\n\};')
if (!$hm.Success) { Fail "Declaracao PrincipalCalendarHub em formato inesperado." }
if ($hm.Value -notmatch '\bdesafio_tita\??\s*:') {
  $hb = $hm.Value.Substring(0,$hm.Value.Length - 3) + $LF + "  desafio_tita?: DesafioTitaCalendar;" + $LF + "};"
  $lib = $lib.Remove($hm.Index,$hm.Length).Insert($hm.Index,$hb)
}
if ($lib -notmatch 'desafio_tita:\s*result\?\.desafio_tita') {
  $anchor = "  } satisfies PrincipalCalendarHub;"
  $lib = ReplaceOnce $lib $anchor ("    desafio_tita: result?.desafio_tita ?? { reviews: [], notebooks: [] }," + $LF + $anchor) "leitura do feed do Desafio"
}

# B) Novas atividades na grade principal.
$ts = $cal.IndexOf("type CalendarActivity =")
$cs = if ($ts -ge 0) { $cal.IndexOf("export function PrincipalCalendar",$ts) } else { -1 }
if ($ts -lt 0 -or $cs -lt 0) { Fail "Nao localizei o tipo CalendarActivity." }
$tb = $cal.Substring($ts,$cs-$ts)
if ($tb -notmatch 'kind:\s*"desafio-review"') {
  $semi = $tb.LastIndexOf(";")
  if ($semi -lt 0) { Fail "Tipo CalendarActivity sem fechamento identificavel." }
  $extra = @'

  | {
      kind: "desafio-review";
      id: string;
      date: string;
      completed: boolean;
      subject: string;
      title: string;
      eyebrow: string;
      dayNo: number;
    }
  | {
      kind: "desafio-notebook";
      id: string;
      date: string;
      completed: boolean;
      subject: string;
      title: string;
      eyebrow: string;
      dayNo: number;
    }
'@
  $tb = $tb.Substring(0,$semi) + $extra + $tb.Substring($semi)
  $cal = $cal.Substring(0,$ts) + $tb + $cal.Substring($cs)
}

if ($cal -notmatch 'activity\.kind === "desafio-review"') {
  $anchor = "    void openLeveling(activity.leveling);"
  $extra = @'
    if (activity.kind === "desafio-review") {
      router.push("/desafio-tita?dia=" + activity.dayNo + "&modo=revisao");
      return;
    }
    if (activity.kind === "desafio-notebook") {
      router.push("/desafio-tita?dia=" + activity.dayNo + "&modo=caderno");
      return;
    }

'@
  $cal = ReplaceOnce $cal $anchor ($extra + $anchor) "abertura da revisao e do caderno"
}

$anchor = 'const revisions = activities.filter((item) => item.kind === "revision").length;'
if ($cal.Contains($anchor)) {
  $cal = ReplaceOnce $cal $anchor 'const revisions = activities.filter((item) => item.kind === "revision" || item.kind === "desafio-review").length;' "contador de revisoes do dia"
}
$anchor = '{completed ? "CONCLUÍDA" : activity.kind === "revision" ? "REVISÃO" : "PENDENTE"}'
if ($cal.Contains($anchor)) {
  $cal = ReplaceOnce $cal $anchor '{completed ? "CONCLUÍDA" : activity.kind === "revision" || activity.kind === "desafio-review" ? "REVISÃO" : activity.kind === "desafio-notebook" ? "CADERNO" : "PENDENTE"}' "etiquetas da grade"
}

$iconOld = @'
  if (activity.kind === "notebook") {
    return <NotebookPen size={15} className={className} />;
  }
  return <Medal size={15} className={className} />;
'@
if ($cal.Contains($iconOld)) {
  $iconNew = @'
  if (activity.kind === "notebook" || activity.kind === "desafio-notebook") {
    return <NotebookPen size={15} className={className} />;
  }
  if (activity.kind === "desafio-review") {
    return <Sparkles size={15} className={className} />;
  }
  return <Medal size={15} className={className} />;
'@
  $cal = ReplaceOnce $cal $iconOld $iconNew "icones dos eventos do Desafio"
}

$anchor = '  const order: Record<CalendarActivity["kind"], number> = {'
if ($cal -notmatch 'const desafioReviews:\s*CalendarActivity\[\]') {
  $extra = @'
  const desafioReviews: CalendarActivity[] = (hub.desafio_tita?.reviews ?? [])
    .filter((item) => Boolean(item.scheduled_for))
    .map((item) => {
      const day = String(item.day_no).padStart(2, "0");
      return {
        kind: "desafio-review" as const,
        id: "desafio-review-" + item.day_no,
        date: item.scheduled_for,
        completed: item.completed,
        subject: "DESAFIO TITÃ",
        title: "Questões selecionadas do dia " + day,
        eyebrow: "DESAFIO · REVISÃO " + day,
        dayNo: item.day_no,
      };
    });

  const desafioNotebooks: CalendarActivity[] = (hub.desafio_tita?.notebooks ?? [])
    .filter((item) => Boolean(item.scheduled_for) && Number(item.card_count ?? 0) > 0)
    .map((item) => {
      const day = String(item.day_no).padStart(2, "0");
      return {
        kind: "desafio-notebook" as const,
        id: "desafio-notebook-" + item.day_no,
        date: item.scheduled_for,
        completed: item.completed,
        subject: "DESAFIO TITÃ",
        title: "Flashcards do dia " + day,
        eyebrow: "DESAFIO · CADERNO " + day,
        dayNo: item.day_no,
      };
    });

'@
  $cal = ReplaceOnce $cal $anchor ($extra + $anchor) "geracao dos eventos do Desafio"
}
$orderMatch = [regex]::Match($cal,'(?s)const order:\s*Record<CalendarActivity\["kind"\],\s*number>\s*=\s*\{.*?\};')
if (!$orderMatch.Success) { Fail "Nao localizei o mapa de ordenacao de atividades." }
if ($orderMatch.Value -notmatch '"desafio-review"') {
  $orderNew = @'
  const order: Record<CalendarActivity["kind"], number> = {
    revision: 0,
    "desafio-review": 1,
    notebook: 2,
    "desafio-notebook": 3,
    leveling: 4,
    simulado: 5,
    pmsc_notebook: 6,
    pcpe: 7,
    "simulado-notebook": 8,
  };
'@
  $cal = $cal.Remove($orderMatch.Index,$orderMatch.Length).Insert($orderMatch.Index,$orderNew)
}
# Localiza o retorno real dentro de buildActivities, tolerando espacos e quebras de linha.
$buildStart = $cal.IndexOf("function buildActivities(")
$groupStart = if ($buildStart -ge 0) { $cal.IndexOf("function groupActivitiesByDate", $buildStart) } else { -1 }
if ($buildStart -lt 0 -or $groupStart -lt 0) {
  Fail "Nao localizei os limites da funcao buildActivities para integrar os eventos."
}
$buildBody = $cal.Substring($buildStart, $groupStart - $buildStart)
$returnPattern = 'return\s+\[[^\]]*\.\.\.revisions[^\]]*\.\.\.notebooks[^\]]*\.\.\.levelings[^\]]*\]\s*\.sort\s*\(\s*\(\s*a\s*,\s*b\s*\)\s*=>\s*\{'
$returnMatch = [regex]::Match($buildBody, $returnPattern)
$hasChallengeReturn = $buildBody -match '\.\.\.desafioReviews' -and $buildBody -match '\.\.\.desafioNotebooks'
if (!$hasChallengeReturn) {
  if (!$returnMatch.Success) {
    $returnLines = ($buildBody -split $LF | Where-Object { $_ -match 'return|\.\.\.revisions|\.\.\.notebooks|\.\.\.levelings' }) -join " | "
    Fail ("Nao localizei o retorno de buildActivities. Trecho encontrado: " + $returnLines)
  }
  $absoluteReturnStart = $buildStart + $returnMatch.Index
  $returnNew = 'return [...revisions, ...desafioReviews, ...notebooks, ...desafioNotebooks, ...levelings].sort((a, b) => {'
  $cal = $cal.Substring(0, $absoluteReturnStart) + $returnNew + $cal.Substring($absoluteReturnStart + $returnMatch.Length)
}

$pendingOld = @'
  const pendingRevisions = hub.revisions.filter(
    (item) => item.scheduled_for && item.status !== "completed",
  ).length;
'@
if ($cal.Contains($pendingOld) -and $cal -notmatch 'hub\.desafio_tita\.reviews\.filter') {
  $pendingNew = @'
  const pendingRevisions =
    hub.revisions.filter((item) => item.scheduled_for && item.status !== "completed").length +
    (hub.desafio_tita?.reviews ?? []).filter((item) => !item.completed).length;
'@
  $cal = ReplaceOnce $cal $pendingOld $pendingNew "total de revisoes pendentes"
}

# Todas as verificacoes ocorrem antes de qualquer escrita.
$hubTypeValidation = [regex]::Match($lib,'(?s)export type PrincipalCalendarHub\s*=\s*\{.*?\n\};')
$checks = @(
  ($lib -match 'export type DesafioTitaCalendarEntry'),
  ($lib -match 'desafio_tita\??:\s*DesafioTitaCalendar'),
  ($hubTypeValidation.Success -and $hubTypeValidation.Value -match '\bdesafio_tita\??\s*:\s*DesafioTitaCalendar;'),
  ($lib -match 'desafio_tita:\s*result\?\.desafio_tita'),
  ($cal -match 'kind:\s*"desafio-review"' -and $cal -match 'kind:\s*"desafio-notebook"'),
  ($cal -match 'modo=revisao'),
  ($cal -match 'modo=caderno'),
  ($cal -match '\.\.\.desafioReviews' -and $cal -match '\.\.\.desafioNotebooks')
)
$checkNames = @(
  "tipo do feed",
  "campo opcional do hub",
  "campo dentro do tipo do hub",
  "carregamento do feed",
  "tipos de atividade",
  "link de revisao",
  "link de caderno",
  "inclusao na grade mensal"
)
for ($i = 0; $i -lt $checks.Count; $i++) {
  if ($checks[$i]) {
    Write-Host ("OK: " + $checkNames[$i]) -ForegroundColor Green
  } else {
    Write-Host ("FALHOU: " + $checkNames[$i]) -ForegroundColor Red
  }
}

if (@($checks | Where-Object { !$_ }).Count -gt 0) { Fail "A validacao final nao passou; nenhum arquivo foi gravado." }

# Analise sintatica TypeScript/TSX dos dois arquivos candidatos, ainda sem gravar no projeto.
if (!(Get-Command node -ErrorAction SilentlyContinue)) {
  Fail "Node.js nao foi encontrado; nenhum arquivo foi alterado."
}
$testDir = Join-Path $env:TEMP ("tita-desafio-calendar-test-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $testDir -Force | Out-Null
$testLib = Join-Path $testDir "principal-calendar-system.ts"
$testCal = Join-Path $testDir "principal-calendar.tsx"
$testJs = Join-Path $testDir "validar-typescript.cjs"
$nodeValidator = @'
const fs = require("node:fs");
const path = require("node:path");
let ts;
try {
  ts = require(require.resolve("typescript", { paths: [process.cwd()] }));
} catch {
  console.error("ERRO: pacote TypeScript nao encontrado no projeto.");
  process.exit(2);
}
const root = process.cwd();
const configPath = ts.findConfigFile(root, ts.sys.fileExists, "tsconfig.json");
if (!configPath) {
  console.error("ERRO: tsconfig.json nao encontrado.");
  process.exit(2);
}
const config = ts.readConfigFile(configPath, ts.sys.readFile);
if (config.error) {
  console.error(ts.flattenDiagnosticMessageText(config.error.messageText, "\\n"));
  process.exit(2);
}
const parsed = ts.parseJsonConfigFileContent(config.config, ts.sys, path.dirname(configPath), {}, configPath);
if (parsed.errors.length) {
  for (const item of parsed.errors) console.error(ts.flattenDiagnosticMessageText(item.messageText, "\\n"));
  process.exit(2);
}
const candidateLib = fs.readFileSync(process.argv[2], "utf8");
const candidateCalendar = fs.readFileSync(process.argv[3], "utf8");
const libPath = path.resolve(root, "lib/principal-calendar-system.ts").toLowerCase();
const calendarPath = path.resolve(root, "components/principal-calendar.tsx").toLowerCase();

function diagnosticsFor(useCandidate) {
  const host = ts.createCompilerHost(parsed.options);
  if (useCandidate) {
    const originalGetSourceFile = host.getSourceFile.bind(host);
    host.getSourceFile = (fileName, languageVersion, onError, shouldCreateNewSourceFile) => {
      const key = path.resolve(fileName).toLowerCase();
      let source;
      if (key === libPath) source = candidateLib;
      else if (key === calendarPath) source = candidateCalendar;
      if (source !== undefined) {
        return ts.createSourceFile(
          fileName,
          source,
          languageVersion,
          true,
          ts.getScriptKindFromFileName(fileName)
        );
      }
      return originalGetSourceFile(fileName, languageVersion, onError, shouldCreateNewSourceFile);
    };
  }
  const program = ts.createProgram({
    rootNames: parsed.fileNames,
    options: parsed.options,
    projectReferences: parsed.projectReferences,
    host
  });
  return ts.getPreEmitDiagnostics(program).filter(
    (item) => item.category === ts.DiagnosticCategory.Error
  );
}
function signature(item) {
  const file = item.file ? path.relative(root, item.file.fileName).replace(/\\/g, "/").toLowerCase() : "<global>";
  const message = ts.flattenDiagnosticMessageText(item.messageText, " ");
  return file + "|" + item.code + "|" + message;
}
const baseline = diagnosticsFor(false);
const candidate = diagnosticsFor(true);
const remaining = new Map();
for (const item of baseline) {
  const key = signature(item);
  remaining.set(key, (remaining.get(key) || 0) + 1);
}
const introduced = [];
for (const item of candidate) {
  const key = signature(item);
  const count = remaining.get(key) || 0;
  if (count > 0) remaining.set(key, count - 1);
  else introduced.push(item);
}
if (introduced.length) {
  console.error("NOVOS ERROS DE TYPESCRIPT DETECTADOS:");
  for (const item of introduced.slice(0, 20)) {
    const location = item.file && item.start !== undefined
      ? item.file.fileName + ":" + item.file.getLineAndCharacterOfPosition(item.start).line
      : "";
    console.error(location + " TS" + item.code + ": " + ts.flattenDiagnosticMessageText(item.messageText, " "));
  }
  process.exit(1);
}
console.log("TYPECHECK OK: nenhum erro novo (" + baseline.length + " preexistentes, " + candidate.length + " apos o patch).");
'@
$nodeStatus = 1
try {
  [IO.File]::WriteAllText($testLib,$lib,[Text.UTF8Encoding]::new($false))
  [IO.File]::WriteAllText($testCal,$cal,[Text.UTF8Encoding]::new($false))
  [IO.File]::WriteAllText($testJs,$nodeValidator,[Text.UTF8Encoding]::new($false))
  & node $testJs $testLib $testCal
  $nodeStatus = $LASTEXITCODE
}
finally {
  Remove-Item $testDir -Recurse -Force -ErrorAction SilentlyContinue
}
if ($nodeStatus -ne 0) { Fail "O teste de sintaxe TypeScript falhou; nenhum arquivo foi gravado." }


if ($lib -eq $libOriginal.Replace($CRLF,$LF) -and $cal -eq $calOriginal.Replace($CRLF,$LF)) {
  Write-Host "A integracao ja estava aplicada. Nenhum arquivo precisou ser alterado." -ForegroundColor Green
  exit 0
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$backup = Join-Path $root (".tita-backups\desafio-calendar-" + $stamp)
New-Item -ItemType Directory -Path $backup -Force | Out-Null
Copy-Item $libPath (Join-Path $backup "principal-calendar-system.ts") -Force
Copy-Item $calPath (Join-Path $backup "principal-calendar.tsx") -Force

if ($libNL -eq $CRLF) { $lib = $lib.Replace($LF,$CRLF) }
if ($calNL -eq $CRLF) { $cal = $cal.Replace($LF,$CRLF) }
try {
  [IO.File]::WriteAllText($libPath,$lib,[Text.UTF8Encoding]::new($false))
  [IO.File]::WriteAllText($calPath,$cal,[Text.UTF8Encoding]::new($false))
}
catch {
  try {
    Copy-Item (Join-Path $backup "principal-calendar-system.ts") $libPath -Force
    Copy-Item (Join-Path $backup "principal-calendar.tsx") $calPath -Force
    Write-Host "Falha ao gravar. Os dois arquivos originais foram restaurados pelo backup." -ForegroundColor Yellow
  }
  catch {
    Write-Host "ATENCAO: confira o backup manualmente em $backup" -ForegroundColor Red
  }
  throw
}

Write-Host ""
Write-Host "CORRECAO APLICADA COM SUCESSO." -ForegroundColor Green
Write-Host "Backup criado em: $backup" -ForegroundColor Cyan
Write-Host "Arquivos corrigidos: lib\principal-calendar-system.ts e components\principal-calendar.tsx"
Write-Host "Atualize o navegador com Ctrl + F5." -ForegroundColor Yellow
