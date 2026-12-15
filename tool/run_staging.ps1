[CmdletBinding()]
param(
    [switch]$HomeScrollDiagnostics
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$configPath = Join-Path $projectRoot 'config/supabase.local.json'
$expectedStagingUrl = 'https://vqoefwrwvifocvmeahku.supabase.co'
$flutterPath = 'C:\flutter\bin\flutter.bat'

function Stop-WithMessage {
    param([Parameter(Mandatory)][string]$Message)

    [Console]::Error.WriteLine($Message)
    exit 1
}

if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    Stop-WithMessage @'
FitTrack Staging configuration was not found.

One-time setup:
1. From the FitTrack project root, run:
   Copy-Item config/supabase.local.example.json config/supabase.local.json
2. Set SUPABASE_URL to the Staging URL shown in the example.
3. In the FitTrack-Staging Supabase Dashboard, open Project Settings > API Keys
   and put its Publishable key in SUPABASE_PUBLISHABLE_KEY. Verify this is the
   key for the Staging project; never use a Secret or service-role key.
4. Preserve SITE_URL and REDIRECT_URL from the intended Staging app setup.
   REDIRECT_URL may be blank if no callback is configured.
5. Run .\tool\run_staging.ps1 from the project root.
'@
}

try {
    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -ErrorAction Stop
} catch {
    Stop-WithMessage 'The local Staging config is not valid JSON. Correct config/supabase.local.json and try again.'
}

$urlProperty = $config.PSObject.Properties['SUPABASE_URL']
$keyProperty = $config.PSObject.Properties['SUPABASE_PUBLISHABLE_KEY']
$siteProperty = $config.PSObject.Properties['SITE_URL']
$redirectProperty = $config.PSObject.Properties['REDIRECT_URL']
if ($config -isnot [pscustomobject]) {
    Stop-WithMessage 'The local config must be a JSON object with the four canonical fields.'
}
$expectedConfigNames = @('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY', 'SITE_URL', 'REDIRECT_URL')
$actualConfigNames = @($config.PSObject.Properties.Name)
if ($actualConfigNames.Count -ne 4 -or
    @($expectedConfigNames | Where-Object { $actualConfigNames -notcontains $_ }).Count -ne 0) {
    Stop-WithMessage 'The local config must contain exactly the canonical fields: SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, SITE_URL, and REDIRECT_URL.'
}

$url = $urlProperty.Value
$publishableKey = $keyProperty.Value
$siteUrl = $siteProperty.Value
$redirectUrl = $redirectProperty.Value
foreach ($entry in @(
    @{ Name = 'SUPABASE_URL'; Value = $url },
    @{ Name = 'SUPABASE_PUBLISHABLE_KEY'; Value = $publishableKey },
    @{ Name = 'SITE_URL'; Value = $siteUrl }
)) {
    if ($entry.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($entry.Value)) {
        Stop-WithMessage "$($entry.Name) must be a non-empty string."
    }
}
if ($redirectUrl -isnot [string]) {
    Stop-WithMessage 'REDIRECT_URL must be a string; use an empty string when no callback is configured.'
}
if ($url -cne $expectedStagingUrl) {
    Stop-WithMessage 'SUPABASE_URL does not match the approved FitTrack-Staging project URL.'
}
if ($publishableKey -match '(?i)(replace[_ -]?with|your[_ -]|placeholder|<[^>]+>)' -or
    $publishableKey -notmatch '^sb_publishable_[A-Za-z0-9_-]{22}_[A-Za-z0-9_-]{8}$') {
    Stop-WithMessage 'SUPABASE_PUBLISHABLE_KEY is a placeholder or not a valid publishable key. Verify it in FitTrack-Staging; do not use a Secret or service-role key.'
}

$parsedSite = $null
if ($siteUrl -match '(?i)(replace[_ -]?with|your[_ -]|placeholder|<[^>]+>)' -or
    -not [Uri]::TryCreate($siteUrl, [UriKind]::Absolute, [ref]$parsedSite) -or
    -not [string]::IsNullOrEmpty($parsedSite.UserInfo)) {
    Stop-WithMessage 'SITE_URL must be a configured absolute site URL.'
}
$siteScheme = $parsedSite.Scheme.ToLowerInvariant()
$siteHost = $parsedSite.Host.ToLowerInvariant()
$siteIsLocalHttp = $siteScheme -eq 'http' -and
    $siteHost -in @('localhost', '127.0.0.1', '::1', '[::1]')
if (($siteScheme -ne 'https' -and -not $siteIsLocalHttp) -or
    [string]::IsNullOrEmpty($siteHost)) {
    Stop-WithMessage 'SITE_URL must use HTTPS, or HTTP on localhost for development.'
}

$authRedirectUri = $null
if (-not [string]::IsNullOrWhiteSpace($redirectUrl)) {
    $parsedRedirect = $null
    if ($redirectUrl -match '(?i)(replace[_ -]?with|your[_ -]|placeholder|<[^>]+>)' -or
        -not [Uri]::TryCreate($redirectUrl, [UriKind]::Absolute, [ref]$parsedRedirect) -or
        -not [string]::IsNullOrEmpty($parsedRedirect.UserInfo)) {
        Stop-WithMessage 'REDIRECT_URL must be a valid configured absolute redirect URI.'
    }

    $redirectScheme = $parsedRedirect.Scheme.ToLowerInvariant()
    $redirectHost = $parsedRedirect.Host.ToLowerInvariant()
    $redirectIsLocalHttp = $redirectScheme -eq 'http' -and
        $redirectHost -in @('localhost', '127.0.0.1', '::1', '[::1]')
    $reservedRedirectScheme = $redirectScheme -in @('javascript', 'data', 'file', 'ftp', 'mailto', 'tel')
    $redirectIsSupported = if ($redirectScheme -eq 'https') {
        -not [string]::IsNullOrEmpty($redirectHost)
    } elseif ($redirectIsLocalHttp) {
        $true
    } else {
        -not [string]::IsNullOrEmpty($redirectHost) -and
        -not $reservedRedirectScheme
    }
    if (-not $redirectIsSupported) {
        Stop-WithMessage 'REDIRECT_URL is not a supported authentication redirect URI.'
    }
    $authRedirectUri = $redirectUrl
}

if (-not (Test-Path -LiteralPath $flutterPath -PathType Leaf)) {
    Stop-WithMessage 'Flutter was not found at C:\flutter\bin\flutter.bat.'
}

$flutterArgs = @(
    'run',
    '-d',
    'chrome',
    "--dart-define=SUPABASE_URL=$url",
    "--dart-define=SUPABASE_PUBLISHABLE_KEY=$publishableKey"
)
if ($null -ne $authRedirectUri) {
    # Bridge canonical REDIRECT_URL into FitTrack's existing Dart define name.
    $flutterArgs += "--dart-define=SUPABASE_AUTH_REDIRECT_URI=$authRedirectUri"
}
if ($HomeScrollDiagnostics) {
    $flutterArgs += '--dart-define=FITTRACK_HOME_SCROLL_DIAGNOSTICS=true'
}

Write-Host 'Validated the canonical FitTrack-Staging configuration. Starting FitTrack in Chrome.'
if ($HomeScrollDiagnostics) {
    Write-Host 'Home scrollbar diagnostics are enabled for this debug session.'
}
Push-Location $projectRoot
try {
    $ErrorActionPreference = 'Continue'
    & $flutterPath @flutterArgs
    $flutterExitCode = $LASTEXITCODE
} catch {
    Stop-WithMessage 'Flutter could not be started. Check the configured Flutter installation and try again.'
} finally {
    Pop-Location
}

if ($null -eq $flutterExitCode) {
    $flutterExitCode = 1
}
exit $flutterExitCode
