# Rojo 빌드 → Open Cloud 로 기존 플레이스에 업로드
# 사전 조건: Studio 에서 최초 1회 "Roblox에 게시" 로 게임/플레이스를 만들어 둘 것 (API 는 기존 플레이스만 갱신)
#
# 환경 변수 (커밋 금지):
#   ROBLOX_API_KEY  Creator Dashboard > Open Cloud > API Keys (개인 계정 키, universe:publish / universe-places:write)
#   ROBLOX_PLACE_ID 시작 플레이스 ID
#
# 사용:
#   .\scripts\publish.ps1            # 버전 저장만 (라이브 반영 X)
#   .\scripts\publish.ps1 -Publish   # 라이브 게시
param([switch]$Publish)

$ErrorActionPreference = "Stop"
$apiKey = $env:ROBLOX_API_KEY
$placeId = $env:ROBLOX_PLACE_ID
if (-not $apiKey -or -not $placeId) {
	throw "ROBLOX_API_KEY 와 ROBLOX_PLACE_ID 환경 변수를 먼저 설정하세요."
}

$root = Split-Path $PSScriptRoot -Parent
$out = Join-Path $root "build.rbxl"
rojo build (Join-Path $root "default.project.json") -o $out
if ($LASTEXITCODE -ne 0) { throw "rojo build 실패" }

$published = if ($Publish) { "true" } else { "false" }
$request = "{""assetId"": $placeId, ""assetType"": ""Place"", ""published"": $published}"

$resp = curl.exe -sS --fail-with-body -X PATCH "https://apis.roblox.com/assets/v1/assets/$placeId" `
	-H "x-api-key: $apiKey" `
	--form-string "request=$request" `
	-F "fileContent=@$out;type=application/octet-stream"
if ($LASTEXITCODE -ne 0) { throw "업로드 실패: $resp" }

$opPath = ($resp | ConvertFrom-Json).path
Write-Host "업로드 접수: $opPath"

for ($i = 0; $i -lt 30; $i++) {
	Start-Sleep -Seconds 2
	$op = curl.exe -sS "https://apis.roblox.com/assets/v1/$opPath" -H "x-api-key: $apiKey" | ConvertFrom-Json
	if ($op.done) {
		if ($op.error) { throw "실패: $($op.error.message)" }
		Write-Host "완료: 버전 $($op.response.revisionId), 게시됨=$($op.response.isPublished)"
		exit 0
	}
}
throw "시간 초과: $opPath 상태를 나중에 확인하세요."
