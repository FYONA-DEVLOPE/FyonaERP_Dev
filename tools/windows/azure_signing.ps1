# Prepares Azure Artifact Signing for tools/windows/sign.ps1 on a build runner.
# Run after `azure/login` (OIDC): nothing secret is read or stored here.
#   AZURE_SIGN_ENDPOINT   https://<region>.codesigning.azure.net
#   AZURE_SIGN_ACCOUNT    the Artifact Signing account name
#   AZURE_SIGN_PROFILE    the certificate profile name
# Leaves WINDOWS_SIGN_DLIB / WINDOWS_SIGN_METADATA / WINDOWS_SIGN_TIMESTAMP in
# the job environment. See docs/WINDOWS_SIGNING_AR.md.
$ErrorActionPreference = 'Stop'

$version = '1.0.151'
$sha256 = '35375a4bc4e1102da729fc3d8d9925f774c3baae6b8b7ff6398d948ca9ab0d8a'

foreach ($n in 'AZURE_SIGN_ENDPOINT', 'AZURE_SIGN_ACCOUNT', 'AZURE_SIGN_PROFILE') {
  if (-not [Environment]::GetEnvironmentVariable($n)) { throw "$n is not set" }
}
$endpoint = [uri]$env:AZURE_SIGN_ENDPOINT
if ($endpoint.Scheme -ne 'https' -or -not $endpoint.Host.EndsWith('.codesigning.azure.net')) {
  throw 'AZURE_SIGN_ENDPOINT must be https://<region>.codesigning.azure.net'
}

$dir = Join-Path $env:RUNNER_TEMP 'artifact-signing'
New-Item -ItemType Directory -Force $dir | Out-Null
$pkg = Join-Path $dir 'client.zip'
# Microsoft's signing client, one fixed version, refused if a byte differs.
Invoke-WebRequest "https://api.nuget.org/v3-flatcontainer/microsoft.artifactsigning.client/$version/microsoft.artifactsigning.client.$version.nupkg" -OutFile $pkg
if ((Get-FileHash $pkg -Algorithm SHA256).Hash -ne $sha256) { throw 'signing client: unexpected file' }
Expand-Archive $pkg -DestinationPath (Join-Path $dir 'client') -Force
$dlib = Join-Path $dir 'client\bin\x64\Azure.CodeSigning.Dlib.dll'
if (-not (Test-Path $dlib)) { throw 'signing client: dlib not found' }

# Only the Azure CLI session opened by azure/login may be used.
$meta = Join-Path $dir 'metadata.json'
@{
  Endpoint               = $endpoint.GetLeftPart([UriPartial]::Authority)
  CodeSigningAccountName = $env:AZURE_SIGN_ACCOUNT
  CertificateProfileName = $env:AZURE_SIGN_PROFILE
  ExcludeCredentials     = @(
    'EnvironmentCredential', 'ManagedIdentityCredential', 'WorkloadIdentityCredential',
    'SharedTokenCacheCredential', 'VisualStudioCredential', 'VisualStudioCodeCredential',
    'AzurePowerShellCredential', 'AzureDeveloperCliCredential', 'InteractiveBrowserCredential'
  )
} | ConvertTo-Json | Set-Content $meta -Encoding utf8

"WINDOWS_SIGN_DLIB=$dlib" >> $env:GITHUB_ENV
"WINDOWS_SIGN_METADATA=$meta" >> $env:GITHUB_ENV
"WINDOWS_SIGN_TIMESTAMP=http://timestamp.acs.microsoft.com" >> $env:GITHUB_ENV
'Azure signing is set up'
