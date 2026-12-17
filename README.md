# CLIProxyManager

[English](README.en.md)

<table>
  <tr>
    <td><img src="docs/assets/readme-main-window.png" alt="CLIProxyManager 다중 계정 대시보드" width="260"></td>
    <td><img src="docs/assets/readme-usage-hud.png" alt="OAuth 구독 사용률과 API Key 예상 비용을 함께 보여 주는 expanded Usage HUD" width="260"></td>
    <td><img src="docs/assets/readme-usage-hud-compact.png" alt="계정별 사용률과 API 예상 비용을 세로로 보여 주는 compact Usage HUD" width="100"></td>
  </tr>
</table>

CLIProxyManager는 여러 Claude·Codex OAuth 구독, Claude·OpenAI API Key, 로컬 CLIProxyAPI 서버를 macOS 메뉴바에서 관리하는 앱입니다. 계정마다 전용 명령어를 만들고 모델 라우팅과 round-robin을 설정하며, 구독 사용률과 API 예상 비용을 하나의 Usage HUD에서 확인할 수 있습니다.

## 주요 기능

- Claude·Codex OAuth 계정과 provider별 복수 Claude·OpenAI API Key profile을 한곳에서 추가하고 관리
- OAuth 계정과 API Key profile별 명령어·별칭·순서·Usage HUD 표시 여부와 인증 방식별 설정 관리
- Claude OAuth의 Direct/CLIProxyAPI 연결 선택과 계정별 Claude model mapping
- Codex OAuth와 OpenAI API Key의 Opus·Sonnet·Haiku 역할별 GPT model, reasoning, 감지된 context window, Fast mode 설정
- 선택한 OAuth 계정을 새 CLI session마다 순환하고 session 안에서는 계정을 고정하는 round-robin 명령어
- 로컬 CLIProxyAPI 서버 시작·중지·상태·로그 확인
- 메뉴바, expanded HUD, compact HUD에서 OAuth 구독 사용률과 API Key token·request·예상 비용 확인
- **cpm Command Line Tool**로 터미널이나 SSH에서 proxy·앱·quota·업데이트 관리

## 요구 사항

- macOS 15 이상
- [Claude Code](https://docs.anthropic.com/en/docs/claude-code) 설치
- Claude/Codex OAuth 계정 또는 Claude/OpenAI API Key
- 생성된 터미널 명령어를 사용할 경우 zsh

## 런타임 호환성 지원 매트릭스

| Requirement | 지원 및 복구 |
| --- | --- |
| macOS | macOS 15+ |
| Architecture | Apple silicon `arm64` |
| Shell | 생성된 터미널 함수는 zsh login shell이 필요합니다. |
| Artifact | 지원되는 CLIProxyAPI artifact는 `darwin/arm64`입니다. |
| Claude Code | Claude 기반 terminal function을 생성할 때만 설치가 필요합니다. proxy 시작과 OAuth compatibility는 Claude Code 설치 여부 또는 version으로 차단하지 않습니다. |
| Compatibility | **경고**는 기존 proxy 동작을 유지하면서 다음 단계를 안내합니다. **차단**은 시작, 재시작, proxy update, 생성된 shell 쓰기를 막지만 이미 실행 중인 proxy의 중지는 유지합니다. 표시된 **복구** 안내를 따른 뒤 상태를 새로 고치세요. |

## 설치

배포본은 Developer ID로 서명되고 Apple 공증을 받았습니다. 별도 보안 설정 없이 바로 실행할 수 있습니다.

1. [Releases](https://github.com/woosublee/CLIProxyManager/releases/latest)에서 최신 DMG를 내려받습니다.
2. DMG를 열고 `CLIProxyManager.app`을 `Applications` 폴더로 옮긴 뒤 실행합니다.

이후 업데이트는 앱 안에서 자동으로 확인·설치됩니다. 0.1.44 이하의 자체 서명 배포본을 쓰고 있어도 앱 내 업데이트로 그대로 올라옵니다.

GitHub Releases에서 직접 내려받은 배포본만 사용하세요.

## 시작하기

1. 앱에서 **Add Provider**를 눌러 Claude/Codex OAuth subscription 또는 Claude/OpenAI API Key profile을 추가합니다. 같은 provider의 API Key profile도 여러 개 등록할 수 있습니다.
2. 계정 또는 API Key profile별 Settings에서 nickname과 전용 명령어를 지정합니다. 예: `claude-work`, `codex-personal`
3. 새 터미널을 열거나 다음 명령을 실행합니다.

   ```zsh
   source ~/.zshrc
   ```

4. 지정한 명령어로 실행합니다.

   ```zsh
   claude-work
   codex-personal
   ```

## 계정과 라우팅

- 메인 화면에서 drag handle이나 더보기 메뉴를 사용해 계정 순서를 바꿀 수 있습니다. 같은 순서가 메뉴바와 Usage HUD에도 적용됩니다.
- OAuth 계정은 비활성화했다가 다시 활성화할 수 있고, 계정 상세정보를 흐리거나 Usage HUD 표시 대상에서 제외할 수 있습니다.
- Claude OAuth는 **Direct** 또는 **CLIProxyAPI** 연결을 선택할 수 있습니다. Direct는 Claude Code의 현재 model policy를 사용하고, CLIProxyAPI 연결은 계정별 model mapping을 사용합니다.
- 각 Claude·OpenAI API Key profile은 독립적인 명령어, nickname, model routing, permission 설정과 고유 proxy prefix를 사용합니다.
- Codex OAuth와 각 OpenAI API Key profile은 Opus·Sonnet·Haiku 역할마다 GPT model과 reasoning을 선택할 수 있습니다. 지원 모델에서는 Fast mode를 켤 수 있으며, 감지된 context window는 Claude Code auto-compaction에 반영됩니다.
- **Settings → General → Routing**에서 provider별 round-robin 명령어를 만들 수 있습니다. 최소 2개 계정을 선택하면 새 CLI session마다 다음 계정으로 순환하고, 선택된 계정은 해당 session 동안 고정됩니다.

## 로컬 서버 네트워크 정책

CLIProxyManager가 관리하는 CLIProxyAPI는 `127.0.0.1`에만 bind됩니다. 같은 Mac의 앱과 터미널에서는 사용할 수 있지만, 같은 Wi-Fi·LAN·VPN에 연결된 다른 장치에서는 직접 접속할 수 없습니다. LAN 또는 원격 접근은 현재 지원하지 않습니다.

기본 포트는 Release 앱에서 `18317`, Development build에서 `18318`이며 **Settings → Server**에서 변경할 수 있습니다. 예를 들어 Release 기본 endpoint는 `http://127.0.0.1:18317`입니다.

## 사용량 HUD

**Settings → Usage**에서 메뉴바 사용량과 별도 Usage HUD 표시를 각각 설정할 수 있습니다.

- 창의 투명도와 항상 위 표시 여부를 설정하고, 메뉴바에서 HUD를 다시 표시하거나 숨길 수 있습니다.
- 메인 화면의 각 계정 카드에서 Usage HUD 버튼을 눌러 HUD에 표시할 계정을 선택할 수 있습니다. 선택은 expanded·compact 보기에 함께 적용되고 앱 재실행 후에도 유지됩니다.
- OAuth 계정은 API가 보고한 `5h`, `7d`, `1mo` 기간의 사용률과 reset 시각을 표시합니다.
- 각 Claude·OpenAI API Key profile은 고유 routing prefix로 로컬 CLIProxyAPI usage record를 분리 집계해 Day/Mon token, request, 예상 비용을 표시합니다. 비용은 수집된 usage와 앱의 price catalog를 바탕으로 한 추정치이며 provider 청구서가 아닙니다.
- HUD 우측 상단의 축소·확장 버튼으로 300pt 폭의 expanded 보기와 108pt 폭의 compact 보기를 전환할 수 있습니다.
- compact 보기는 account avatar·이름과 기간별 사용률 또는 Day/Mon 예상 비용을 세로로 표시합니다. loading·unavailable·disabled·stale 상태에서는 `—`와 상태 indicator를 표시합니다.
- 선택한 HUD mode와 account 목록은 앱 재실행 후에도 유지됩니다.

## 터미널과 SSH에서 사용하기

**cpm Command Line Tool**은 터미널과 SSH에서 CLIProxyManager를 제어하는 `cpm` 명령어입니다. 앱의 **Settings → General → Command Line**에서 **Install cpm Command Line Tool**을 선택해 설치할 수 있습니다. 앱에 더 최신 버전이 포함된 경우에만 Update 버튼이 나타납니다.

```zsh
# 상태와 proxy 제어
cpm status [--json]
cpm start
cpm stop
cpm restart
cpm logs --lines 100
cpm logs -f

# 앱 제어
cpm app status
cpm app start
cpm app stop
cpm app restart

# OAuth 구독 사용량과 quota access key
cpm quota
cpm quota --json
cpm quota key status --json
printf '%s\n' "$MANAGEMENT_KEY" | cpm quota key set --stdin
cpm quota key delete

# 앱·CLIProxyAPI 업데이트
cpm update check [app | proxy | all]
cpm update stage [app | proxy | all]
cpm update apply [app | proxy | all] [--yes]
```

## 업데이트

CLIProxyManager는 실행 중 새 앱 버전을 확인하고 Sparkle 안내를 통해 업데이트합니다.

앱 업데이트와 CLIProxyAPI 바이너리 업데이트는 서로 독립적입니다. 앱 시작 시 bundled CLIProxyAPI가 설치본보다 새 버전인지 확인하며, 실행 중인 server에 영향을 주는 적용은 사용자 동의를 받은 뒤 진행합니다.

터미널에서는 대상을 `app`, `proxy`, `all` 중에서 선택할 수 있습니다.

```zsh
cpm update check all
cpm update stage all
cpm update apply all --yes
```

### Swift 빌드 엔진과 산출물 위치

Makefile은 SwiftPM 기본값과 같은 `swiftbuild` 엔진을 사용합니다. deprecated된 이전 엔진이 필요하면 `SWIFT_BUILD_SYSTEM=native`로 지정합니다.

swiftbuild는 산출물 bundle에 서명하는데, iCloud Drive가 동기화 폴더의 디렉터리에 붙이는 Finder 정보 때문에 `~/Documents` 같은 동기화 폴더 안의 `.build`에서는 서명이 실패합니다. 그래서 checkout이 동기화 폴더 안에 있고 `SWIFT_SCRATCH_ROOT`를 지정하지 않았다면, Makefile이 SwiftPM 산출물을 자동으로 `~/Library/Caches/CLIProxyManager` 아래에 둡니다. 다른 위치를 쓰려면 셸 설정에 지정합니다.

```sh
export SWIFT_SCRATCH_ROOT="$HOME/Library/Caches/CLIProxyManager"
```

checkout마다 그 아래 별도 하위 폴더를 사용하므로 여러 worktree가 충돌하지 않습니다. `make distclean`은 해당 폴더도 지웁니다. 동기화 폴더에서도 `.build`를 그대로 쓰려면 `SWIFT_SCRATCH_ROOT=`처럼 빈 값을 지정합니다.

### CLIProxyAPI artifact 관리

CLIProxyAPI 실행 파일은 Git에 직접 저장하지 않습니다. `Sources/CLIProxyManagerApp/Resources/cliproxyapi/cliproxyapi.manifest.json`이 upstream URL·archive SHA-256·추출 binary SHA-256·크기·version metadata·`darwin/arm64` target을 고정하는 trust anchor입니다.

- `swift build`, `swift test`, `make ci-build`은 source-only 작업이며 CLIProxyAPI archive를 내려받지 않습니다. 따라서 clean checkout에서 `swift run CLIProxyManager`는 proxy를 실행할 수 있는 지원 경로가 아닙니다.
- 로컬에서 proxy를 포함한 개발 앱을 실행하려면 `make development-bundle BUILD_DIR=build-development`로 검증된 development bundle을 만들고 `open build-development/CLIProxyManager.app`를 사용합니다. 평소 실행은 `make run`을 사용합니다.
- 실행 가능한 app bundle, `make verify-bundle-structure`, DMG·release build는 manifest에 고정된 archive를 `.build/cliproxyapi/` cache로 resolve하고 매번 checksum·크기·arm64 architecture·version metadata를 검증합니다.
- 기본 build는 검증된 cache를 먼저 사용하고, cache가 없거나 손상됐으면 manifest의 pinned HTTPS URL에서 archive를 내려받습니다. `CLIPROXYAPI_OFFLINE=1`을 지정하면 cache-only로 동작하며, 유효한 cache가 없으면 network fallback 없이 실패합니다. 오래된 hash별 cache는 `make prune-bundled-proxy-cache`로 정리할 수 있습니다.
- upstream binary를 갱신할 때는 `scripts/vendor-cliproxyapi.sh <version>`을 실행해 manifest만 갱신합니다. 이 명령은 targeted release asset과 `checksums.txt`, extracted arm64 binary metadata를 검증합니다.

이 방식은 앞으로 일반 Git history에 대형 binary가 추가되는 것을 막습니다. 이미 과거 history에 있는 binary object를 줄이는 Git history rewrite와 Git LFS 도입은 이 절차의 범위가 아닙니다.

### Maintainer release 절차

앱 version과 build number의 유일한 수동 편집 source는 `release/version.json`입니다. `Makefile`이나 `Info.plist`의 값을 직접 수정하지 마세요.

```bash
# 1. release/version.json의 version과 build를 함께 올린 뒤 plist mirror 동기화
scripts/sync-release-version.sh
scripts/sync-release-version.sh --check

# 2. identity 확인
scripts/resolve-release-version.sh json | plutil -p -

# 3. GitHub Actions의 Notarized Release workflow를 canonical tag로 실행
scripts/resolve-release-version.sh tag
```

Official release는 source plist, GitHub tag, previous appcast build, app bundle, DMG filename, generated appcast를 비교한 뒤에만 tag와 Release를 생성합니다. Published build 이하이거나 GitHub 조회가 실패하면 release는 중단됩니다.

Notarized Release workflow는 `DEVELOPER_ID_CERTIFICATE_BASE64`, `DEVELOPER_ID_CERTIFICATE_PASSWORD`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64`, `SPARKLE_PRIVATE_KEY` secret을 사용합니다. 앱과 DMG를 각각 공증·staple한 뒤 appcast를 생성하므로 Sparkle 서명은 staple된 DMG를 기준으로 합니다.

Local fallback은 CI release를 실행할 수 없고 이전 appcast를 별도로 검증할 수 있을 때만 사용합니다. Keychain에 Developer ID Application identity와 `woosublee-notary` notarytool profile이 있어야 합니다.

```bash
scripts/release-local.sh "$(scripts/resolve-release-version.sh tag)" \
  --previous-appcast /path/to/verified-previous-appcast.xml
```

Fallback artifact의 `release-provenance.json`에는 `local-fallback` trust가 기록됩니다. CI release와 local fallback을 동시에 실행하지 마세요. `ALLOW_LOCAL_RELEASE_CLOBBER=1`은 이미 성공한 release를 교체하는 옵션이 아니라, 같은 commit의 tag가 만들어진 뒤 upload만 실패한 partial publish를 재개하는 용도입니다.

## Pull request 및 main CI

모든 pull request와 `main` push는 고정된 `macos-26` runner에서 읽기 전용 CI를 실행합니다. 이 workflow는 `contents: read` 권한만 사용하며 secret, signing identity·certificate, signing artifact를 사용하거나 생성·업로드하지 않습니다. Required check 이름은 다음 네 개로 정확히 고정됩니다.

| Check | PR 전 로컬 실행 명령 |
| --- | --- |
| `Build` | `make ci-build` |
| `Test` | `make test` |
| `Script tests` | `bash scripts/run-script-tests.sh` |
| `Package structure` | `make verify-bundle-structure` |

`verify-bundle-structure`는 package structure 검증만을 위해 unsigned development bundle을 만듭니다. 이 bundle은 signing·notarization을 거치지 않으며 distributable release로 취급하거나 배포해서는 안 됩니다. 수동 **Notarized Release** GitHub Actions workflow는 이 CI와 별개의 release 절차로 유지되며, PR/main CI는 artifact를 sign하거나 publish하지 않습니다.

### Ruleset 단계적 적용 및 복구

Required check enforcement는 workflow와 분리해 다음 순서로 적용합니다.

1. CI workflow를 먼저 merge합니다.
2. 첫 번째 `main` 실행이 `Build`, `Test`, `Script tests`, `Package structure`라는 정확한 check 이름을 모두 출력하는지 GitHub Actions에서 확인합니다. 이름의 대소문자와 공백도 ruleset과 일치해야 합니다.
3. 확인 후 repository root에서 ruleset을 적용합니다.

   ```bash
   gh api --method POST repos/woosublee/CLIProxyManager/rulesets \
     --input .github/rulesets/main-ci.json
   ```

4. 적용된 `main`의 effective rules를 확인합니다.

   ```bash
   gh ruleset check main --repo woosublee/CLIProxyManager
   ```

Check 이름이나 ruleset 설정이 잘못되어 merge가 막히면 CI workflow는 보존하고 `main-ci` ruleset만 비활성화하거나 삭제합니다. 비활성화하려면 ruleset ID를 확인한 뒤 enforcement만 `disabled`로 바꿉니다.

```bash
RULESET_ID="$(gh api repos/woosublee/CLIProxyManager/rulesets \
  --jq '.[] | select(.name == "main-ci") | .id')"
gh api --method PUT "repos/woosublee/CLIProxyManager/rulesets/$RULESET_ID" \
  --raw-field enforcement=disabled
```

ruleset을 제거해야 하면 같은 ID로 삭제합니다.

```bash
gh api --method DELETE "repos/woosublee/CLIProxyManager/rulesets/$RULESET_ID"
```

그 후 CI workflow를 다시 실행해 실제 check 이름과 configuration을 수정·확인한 다음, 위 단계에 따라 ruleset만 다시 적용합니다.

## 로그와 진단

**Settings → Advanced**의 Log level은 Info와 Debug 두 단계입니다.

- **Info**는 앱 시작, 설정 저장, CLIProxyAPI 시작·중지·재시작, 앱·proxy 업데이트 결과와 실패 요약을 기록합니다.
- **Debug**는 민감하지 않은 추가 기술 문맥을 기록하고 CLIProxyAPI YAML의 `debug: true`를 적용합니다. API key, OAuth token, management key, email, prompt, raw request/response는 Debug에서도 기록하지 않습니다.
- CLIProxyManager app log는 `~/.cliproxy-manager/logs/app.log`(Development build는 `~/.cliproxy-manager/dev/logs/app.log`)에 저장됩니다. 파일은 `0600`, 디렉터리는 `0700` 권한을 사용하고 1 MiB에서 `app.log.1`로 회전합니다.
- CLIProxyAPI proxy log는 `~/.cliproxy-manager/auth/logs/`에 별도로 저장되며 `cpm logs`는 계속 이 proxy log만 표시합니다.
- app log 파일을 안전하게 만들거나 쓸 수 없으면 앱과 proxy는 중단되지 않고 macOS unified logging으로 계속 기록합니다. Advanced의 **App log**가 unavailable을 표시하면 managed logs 경로의 symlink·파일 권한을 수정한 뒤 앱을 재시작하세요.

## 문제 해결

### 터미널에서 명령어를 찾을 수 없음

새 터미널을 열거나 다음을 실행합니다.

```zsh
source ~/.zshrc
```

계정 Settings에서 지정한 명령어가 비어 있지 않은지도 확인하세요.

### 로컬 서버에 연결할 수 없음

앱에서 서버 상태와 **Settings → Server**의 port를 확인하고, 필요하면 서버를 중지한 뒤 다시 시작하세요. CLIProxyAPI는 local-only이므로 반드시 같은 Mac에서 `http://127.0.0.1:<설정된 port>`로 연결해야 합니다. 다른 장치의 LAN IP나 `0.0.0.0`으로는 접속할 수 없습니다. 계속 문제가 있으면 **Advanced** 설정에서 로그를 확인합니다.

### 앱이 처음 실행되지 않음

공증된 배포본은 보안 경고 없이 실행됩니다. 경고가 나타나면 GitHub Releases에서 내려받은 DMG인지 확인하고 최신 DMG로 다시 설치하세요.

## 보안

앱은 OAuth 프로필과 설정을 `~/.cliproxy-manager` 아래에서 관리합니다. 현재 릴리스는 각 API Key profile의 실제 key를 `~/.cliproxy-manager/api-keys/`의 별도 평문 파일에 저장하며, macOS Keychain으로 전환하는 설정은 제공하지 않습니다. Key는 `config.json`과 generated shell function에 포함되지 않습니다. 앱은 디렉터리에 `0700`, 각 key와 lock 파일에 `0600` 권한을 적용하지만 macOS 계정에 접근할 수 있는 사용자는 값을 읽을 수 있습니다. 이 디렉터리를 복사·공유하거나 저장소에 커밋하지 마세요.

## 라이선스

CLIProxyManager는 [MIT License](LICENSE)를 따릅니다. 앱은 MIT License의 [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI)를 포함하거나 관리합니다.
