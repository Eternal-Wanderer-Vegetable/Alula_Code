param(
    [Parameter(Mandatory)]
    [string]$Checkout,
    [string]$Flutter = 'flutter'
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'This fixture requires Windows.' }
$repo = (Resolve-Path -LiteralPath $Checkout).Path
$runner = Join-Path $repo 'app/windows/runner/main.cpp'
git -C $repo diff --quiet HEAD -- app/windows/runner/main.cpp
if ($LASTEXITCODE) { throw 'The Windows runner must match HEAD before the fixture.' }

$original = [IO.File]::ReadAllBytes($runner)
$encoding = [Text.UTF8Encoding]::new($false, $true)
$source = $encoding.GetString($original)
$openAnchor = "  // Attach to console when present (e.g., 'flutter run') or create a"
$closeAnchor = '  ::CoUninitialize();'
if ([regex]::Matches($source, [regex]::Escape($openAnchor)).Count -ne 1 -or
    [regex]::Matches($source, [regex]::Escape($closeAnchor)).Count -ne 1) {
    throw 'Unexpected runner source anchors.'
}
$setup = @'
  // This fixture is inserted for the test build and restored afterward.
  wchar_t fixture_path[256];
  const DWORD fixture_path_size = ::GetEnvironmentVariableW(
      L"ALULA_THM03_REGISTRY_ROOT", fixture_path, _countof(fixture_path));
  HKEY fixture_root = nullptr;
  if (fixture_path_size == 0 || fixture_path_size >= _countof(fixture_path) ||
      ::RegOpenKeyExW(HKEY_CURRENT_USER, fixture_path, 0, KEY_ALL_ACCESS,
                      &fixture_root) != ERROR_SUCCESS) {
    return EXIT_FAILURE;
  }
  if (::RegOverridePredefKey(HKEY_CURRENT_USER, fixture_root) != ERROR_SUCCESS) {
    ::RegCloseKey(fixture_root);
    return EXIT_FAILURE;
  }

'@
$cleanup = @'

  ::RegOverridePredefKey(HKEY_CURRENT_USER, nullptr);
  ::RegCloseKey(fixture_root);
'@
$eol = if ($source.Contains([string][char]13 + [char]10)) {
    [string][char]13 + [char]10
} else { [string][char]10 }
$patched = $source.Replace($openAnchor, ($setup -replace '\r?\n', $eol) + $eol + $openAnchor)
$patched = $patched.Replace($closeAnchor, $closeAnchor + $eol + ($cleanup -replace '\r?\n', $eol))
$patched = $patched.Replace('#include <windows.h>',
    '#include <windows.h>' + $eol + '#pragma comment(lib, "advapi32.lib")')

$root = 'Software\AlulaParityThemeProbe-' + [Guid]::NewGuid().ToString('N')
$suffix = 'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$value = 'AppsUseLightTheme'
$registry = [Microsoft.Win32.Registry]::CurrentUser
$systemKey = 'HKEY_CURRENT_USER\' + $suffix
$systemBefore = [Microsoft.Win32.Registry]::GetValue($systemKey, $value, $null)
$originalRoot = $env:ALULA_THM03_REGISTRY_ROOT
$originalBrightness = $env:ALULA_THM03_INITIAL_BRIGHTNESS

try {
    [IO.File]::WriteAllText($runner, $patched, $encoding)
    $env:ALULA_THM03_REGISTRY_ROOT = $root
    Push-Location (Join-Path $repo 'app')
    try {
        foreach ($initial in @('light', 'dark')) {
            $key = $registry.CreateSubKey("$root\$suffix")
            try {
                $key.SetValue($value, [int]($initial -eq 'light'), 'DWord')
            } finally {
                $key.Dispose()
            }
            $env:ALULA_THM03_INITIAL_BRIGHTNESS = $initial
            & $Flutter test --no-pub --reporter expanded integration_test/system_color_theme_windows_test.dart -d windows
            if ($LASTEXITCODE) { throw "Windows native $initial startup fixture failed." }
        }
    } finally {
        Pop-Location
    }
} finally {
    [IO.File]::WriteAllBytes($runner, $original)
    [Environment]::SetEnvironmentVariable('ALULA_THM03_REGISTRY_ROOT', $originalRoot)
    [Environment]::SetEnvironmentVariable('ALULA_THM03_INITIAL_BRIGHTNESS', $originalBrightness)
    $registry.DeleteSubKeyTree($root, $false)
}
$systemAfter = [Microsoft.Win32.Registry]::GetValue($systemKey, $value, $null)
if ($systemAfter -ne $systemBefore) { throw 'The real system preference changed during the fixture.' }
'Both native startup modes passed, with a clean runner source and intact system preference.'
