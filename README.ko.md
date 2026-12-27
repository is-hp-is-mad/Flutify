<div align="center">

<img src="assets/brand/flutify_logo_1024.png" width="112" alt="Flutify" />

# Flutify

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md) · [فارسی](README.fa.md)

**Flutter + Rust(`flutify_core`)** 기반의 크로스 플랫폼 Spotify 서드파티 클라이언트 · Windows (x64 / ARM64) · Android · macOS · iOS · Linux

[다운로드](https://github.com/is-hp-is-mad/Flutify/releases)

[![정식 버전](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?label=Release&color=2ea44f&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases/latest)
[![Beta](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-beta&label=Beta&color=1f6feb&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)
[![Self-Test](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-selftest&label=Self-Test&color=d97706&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)

</div>

---

## ✨ 주요 기능

### 🎧 음악 감상과 라이브러리
- **간편한 로그인과 탐색**: 앱 안의 Spotify 공식 로그인 페이지에서 한 번만 로그인하면 세션과 토큰이 자동으로 유지됩니다. 홈, 탐색(WatchFeed), 검색, 플레이리스트, 앨범, 아티스트, 팟캐스트 프로그램과 에피소드, Canvas 움직이는 커버를 지원합니다
- **전곡 재생과 동시 다운로드**: Widevine(Windows WebView2 / Android Media3 / Linux Chrome), FairPlay(macOS / iOS), 프로토콜 스트리밍 복호화를 지원합니다. 파일의 음량 데이터를 이용한 자동 음량 평준화(ReplayGain), 곡 사이 페이드, 재시작 후 이어서 재생도 지원합니다
- **2단 재생 대기열**: ‘다음에 재생(직접 추가한 대기열)’과 ‘플레이리스트/앨범에서 이어지는 곡(컨텍스트 대기열)’, 셔플, 목록 반복, 한 곡 반복을 지원합니다
- **여러 계정의 플레이리스트 백업**: 여러 Spotify 계정을 연결해 좋아요 표시한 곡과 저장한 플레이리스트를 계정별로 따로 백업할 수 있습니다. 파일은 원자적으로 기록되며, 원하는 항목만 골라 현재 계정으로 가져와 합칠 수 있습니다. 백업할 때마다 로그인하지 않은 상태에서 플레이리스트의 공개 여부를 확인해 표시하며, 공개 플레이리스트는 ID로, 비공개 플레이리스트는 저장된 곡으로 가져옵니다

### 📝 가사
- **여러 출처의 가사와 번역 정렬**: 공식 동기화 가사를 먼저 가져오고, 없으면 [LRCLIB](https://lrclib.net)에서 자동으로 채웁니다. 원하면 QQ Music / NetEase Music 커뮤니티 번역을 켜서 타임라인에 정확히 맞춰 볼 수 있으며, 구 단위 중국어 간체·번체 변환도 지원합니다
- **몰입형 화면과 데스크톱 통합**: Apple 스타일의 흐르는 배경과 한 줄씩 초점이 옮겨 가는 애니메이션, 데스크톱 몰입형 가사(`F11`), Windows 작업 표시줄에 내장되는 가사
- **Super lyrics(슈퍼 가사)**: 화면 전체에 가사만 표시합니다. 스타일을 조절할 수 있고, 다른 모니터와 Xiaomi 휴대폰 후면 디스플레이에도 동시에 표시할 수 있습니다(`Shift+F11`, [설명](docs/SUPER_LYRICS.md) 참고)

### 📡 Spotify Connect
- **양방향 제어와 수신 기능**: Dealer WebSocket과 `connect-state/v1` 프로토콜을 기반으로 같은 계정의 다른 기기를 제어할 수 있고, 이 기기를 다른 기기에서 찾아 제어할 수 있는 재생 기기로 등록할 수도 있습니다. 재생 상태와 진행 위치는 양방향으로 동기화됩니다
- **기기 이름 변경**: Connect에 표시되는 현재 기기의 이름을 설정에서 바꿀 수 있습니다

### 🎨 화면, 조작, 네트워크
- **재질과 테마**: MD3E(Material 3 Expressive)와 소프트 라이트 글라스(Hyper Glass) 두 가지 재질 중에서 고를 수 있고, 다크/라이트 및 완전한 검은색 배경을 지원하며, 강조 색상은 앨범 커버에 맞춰 자동으로 바뀔 수 있습니다
- **반응형 화면과 단축키**: 데스크톱에서는 3단 레이아웃을 쓰고, 창이 좁아지면 모바일용 플로팅 하단 바로 자동 전환됩니다. 시스템 미디어 제어(SMTC / MPRIS / MediaSession / 잠금 화면), 앱 내 단축키, 사용자 지정 전역 단축키를 지원합니다
- **네트워크 경로와 캐시 관리**: 시스템 프록시 / 수동 HTTP 프록시, 작업별로 분리된 Rust HTTP/2 연결 풀, 선택 사항인 `FlutifyPS` HTTPS 리버스 프록시와 네트워크 출구 국가/지역에 따른 자동 전환을 지원합니다. 데스크톱에서는 오디오, 커버, 가사 캐시를 각각 다른 폴더로 옮길 수 있고, 한도에 따라 자동으로 정리됩니다
- **앱 내 업데이트**: `self-test` / `beta` / `release` 채널의 업데이트를 확인하고 설치할 수 있습니다

---

## 🏗️ 기술 구조

Flutify는 **Flutter 표현 계층 + 응집도 높은 도메인 서비스 포트 + Rust 코어 백엔드**로 이루어진 계층 구조를 사용합니다(의존 방향과 규칙은 [CODE_STANDARDS.md](docs/CODE_STANDARDS.md) 참고):

| 계층 | 디렉터리 | 역할 |
|---|---|---|
| **조립 및 시작 계층** | `lib/app/`, `lib/bootstrap/` | 컴포지션 루트가 모든 상태를 만들고 기능 간 연동을 연결하며, 시작할 때 실제 서비스 또는 자체 테스트용 서비스를 구성 |
| **UI 및 상태 계층** | `lib/ui/`, `lib/providers/`, `lib/theme/`, `lib/l10n/` | 반응형 화면, 테마/유리 렌더링, 화면 문구, 재생/라이브러리/Connect 상태 조율 |
| **서비스 및 포트 계층** | `lib/services/` | 저장소(`storage/`), 재생 제어(`playback/`), 백업(`backup/`), EME 루프백 호스트 페이지(`eme/`), Connect, 가사 등을 독립된 모듈로 분리 |
| **Rust 코어 계층** | `rust/flutify_core/` | `flutter_rust_bridge`를 통해 통합 HTTP/2 클라이언트와 요청별 프록시 분리, 세션/TOTP 토큰의 single-flight 갱신, AP 프로토콜(DH/Shannon/Mercury/AudioKey), 분할 동시 다운로드, Protobuf/Pathfinder/WatchFeed/LRC/OpenCC 인코딩·디코딩, 캐시/백업의 원자적 파일 작업을 제공 |

---

## 📦 설치

[Releases](https://github.com/is-hp-is-mad/Flutify/releases)에서 사용하는 플랫폼에 맞는 설치 파일을 내려받으세요:

| 플랫폼 | 설치 파일 / 압축 파일 | 설명 |
|---|---|---|
| **Windows x64** | `*-windows-x64-setup.exe` 또는 `*-windows-x64.zip` | 설치 버전 또는 압축만 풀면 되는 휴대용 버전. MSVC 런타임이 포함되어 있으며, 재생에는 WebView2 런타임이 필요합니다(Windows 11에는 기본 포함) |
| **Windows ARM64** | `*-windows-arm64-setup.exe` 또는 `*-windows-arm64.zip` | 네이티브 ARM64 설치 버전 또는 휴대용 버전 |
| **Android** | `*-android-arm64-v8a.apk` | 대부분의 휴대폰은 이 버전을 선택하세요. 아키텍처를 잘 모르겠다면 `*-android-universal.apk`를 선택하면 됩니다 |
| **macOS** | `*-macos.zip` | FairPlay EME 재생 지원 포함. Developer ID 서명과 Apple 공증을 받지 않았습니다. 자세한 내용은 [macOS 설명](docs/MACOS.md) 참고 |
| **iOS 15 이상(셀프 테스트 버전만)** | `*-ios-unsigned.ipa` | 서명되지 않아 본인의 Apple 계정으로 서명한 뒤 설치해야 합니다. 실제 기기에서 아직 충분히 검증되지 않았습니다. 자세한 내용은 [iOS 설명](docs/IOS.md) 참고 |
| **Linux** | `*-linux-x64.deb` 또는 `*-linux-x64.tar.gz` | Debian/Ubuntu에서는 `.deb`를 사용하세요(`sudo apt install ./Flutify-*-linux-x64.deb`). 실행하려면 `libmpv`가 필요하고, 전곡 재생에는 시스템의 Chrome/Chromium(Widevine 포함)을 사용합니다. 자세한 내용은 [Linux 설명](docs/LINUX.md) 참고 |

**HarmonyOS(테스트 지원, API 17+)**: HarmonyOS는 현재 테스트 지원 단계이며 작동하지 않을 수 있습니다. Releases에서는 HarmonyOS 설치 파일을 제공하지 않으므로 직접 빌드하고 직접 서명한 뒤 설치해야 합니다. 방법은 [HarmonyOS 설명](docs/HARMONYOS.md)을 참고하세요.

### 빠른 시작
1. 처음 실행하면 ‘Settings → Log in’(설정 → 로그인)으로 들어가, 열리는 Spotify 공식 로그인 페이지에서 로그인합니다.
2. 현재 네트워크에서 Spotify에 직접 연결할 수 없다면 ‘Settings → Network’(설정 → 네트워크)에서 시스템/수동 HTTP 프록시를 설정하거나, ‘Spotify gateway’(Spotify 리버스 프록시)를 켜고 자동 지역 감지와 함께 사용할 수 있습니다(`https://cloudflare.com/cdn-cgi/trace`로 출구 국가/지역을 판단).
3. 데스크톱에서는 ‘Settings → Storage & backup’(설정 → 저장소 및 백업)에서 오디오, 커버, 가사의 캐시 폴더를 각각 바꿀 수 있습니다(변경할 때 기존 캐시를 자동으로 옮길 수 있음).

---

## 🌐 선택 사항: 직접 구축하는 서비스

[FlutifyPS](https://github.com/is-hp-is-mad/FlutifyPS)는 Flutify에서 선택적으로 쓸 수 있는 자체 구축형 HTTPS 리버스 프록시 서비스로, Spotify API, 미디어 다운로드, Connect 연결을 처리합니다. 현재 네트워크에서 Spotify에 직접 접속할 수 있다면 구축할 필요가 없습니다.

> [!WARNING]
> **Cloudflare를 리버스 프록시로 사용하면 Spotify 계정이 정지될 확률이 매우 높은 것으로 알려져 있습니다. 리버스 프록시는 신중하게 사용하세요.**

구축 방법은 [FlutifyPS 구축 및 연결 설명](https://github.com/is-hp-is-mad/FlutifyPS#部署)을 참고하세요. 구축한 뒤 ‘Settings → Network → Spotify gateway’에 HTTPS 주소와 인증 정보를 입력하면 됩니다.

---

## 🧪 알려진 주의 사항

- **macOS**: Developer ID 서명과 공증을 받지 않아, 처음 열 때 시스템의 ‘개인정보 보호 및 보안’에서 허용해야 합니다.
- **iOS**: 설치 파일이 서명되지 않아 iPhone에 바로 설치할 수 없습니다. 무료 Apple 계정으로 서명한 앱은 7일마다 다시 서명해야 합니다. 자세한 내용은 [iOS 설명](docs/IOS.md)을 참고하세요.
- **Linux**: WebView가 내장되어 있지 않습니다. 전곡 재생에는 컴퓨터에 설치된 Google Chrome / Chromium(Widevine 포함)과 `libmpv`가 필요하고, 일부 데스크톱 환경에서는 시스템 트레이/작업 표시줄 확장 기능이 제한됩니다. 자세한 내용은 [Linux 설명](docs/LINUX.md)을 참고하세요.
- **HarmonyOS(테스트 지원)**: 작동하지 않을 수 있습니다. 앱 안의 Spotify 웹페이지에서 로그인할 수 있습니다(실제 기기에서는 아직 확인하지 않음). 되지 않으면 `sp_dc`를 직접 입력하세요. 기본 재생 방식으로는 암호화된 곡을 재생할 수 없고 암호화되지 않은 오디오(일부 팟캐스트 등)만 재생할 수 있으며, 슈퍼 가사를 다른 화면에 따로 표시하는 기능도 아직 지원하지 않습니다. 자세한 내용은 [HarmonyOS 설명](docs/HARMONYOS.md)을 참고하세요.

문제가 있으면 언제든지 [Issue](https://github.com/is-hp-is-mad/Flutify/issues)를 등록해 주세요.

---

## ⚠️ 면책 조항

- 이 프로젝트는 비공식 서드파티 클라이언트이며 **Spotify AB와 아무런 관련이 없습니다**. `Spotify`는 Spotify AB의 등록 상표입니다.
- 이 프로젝트는 학습, 연구, 교류 목적으로만 제공됩니다. 서드파티 클라이언트 사용은 Spotify 서비스 약관에 위배될 수 있으며, **계정이 제한될 위험이 있으므로 부계정 사용을 권장합니다**. 그에 따른 결과는 사용자 본인이 책임집니다.
- 이 프로젝트는 어떤 오디오나 저작권이 있는 콘텐츠도 제공하거나 저장하지 않습니다. 모든 데이터는 사용자 본인의 Spotify 계정과 공개된 가사 출처에서 가져옵니다.
- 정식 서비스를 응원해 주세요. Spotify Premium을 구독해 주세요.

---

## 📄 라이선스와 개발

- 라이선스: [MIT License](LICENSE). 함께 제공되는 서드파티 구성 요소 고지는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 참고하세요.
- 개발 및 빌드 가이드: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)를 참고하세요.

## 🙏 감사의 말

피드백과 지원을 보내 주신 <a href="https://linux.do">LINUX DO</a> 커뮤니티에 감사드립니다.
