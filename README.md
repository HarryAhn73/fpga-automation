# FPGA 개발 자동화 - AI 기반 빌드/테스트/디버깅 파이프라인

> 퀀텀점프클럽 특이점 빌더스 최종 프로젝트
> 작성자: 안혁종 연구소장
> 작성일: 2026-03-27

---

## 1. 프로젝트 개요

### 프로젝트명
**FPGA 개발 자동화 - AI Agent 기반 빌드/테스트/디버깅 파이프라인**

### 배경
FPGA 개발은 전통적으로 다음과 같은 반복 사이클을 거친다:

```
코드 작성 → 합성(Synthesis) → 배치배선(Place & Route) → 비트스트림 생성 → FPGA 프로그래밍 → 테스트 → 결과 분석 → 코드 수정 → ...
```

이 과정에서 한 번의 빌드에 **10~30분**이 소요되며, 개발자는 빌드가 완료될 때까지 기다렸다가 수동으로 테스트하고, 결과를 분석하여 다시 코드를 수정하는 **비효율적인 반복 작업**에 많은 시간을 소비한다.

### 핵심 아이디어
AI Agent(Claude Code)가 **기획부터 RTL 코드 작성, 자동 빌드, 자동 테스트, 결과 분석, 버그 수정까지** 전체 FPGA 개발 사이클을 자율적으로 반복 수행하도록 자동화하여, 개발자의 개입을 최소화하고 개발 시간을 대폭 단축하였다.

### 적용 대상
- **보드**: ALINX AX7103 (Xilinx Artix-7 XC7A100T)
- **구현 기능**: ICMP Echo Reply (Ping Reply) - 하드웨어 수준 네트워크 응답
- **규모**: Verilog RTL 16개 모듈, 3,417줄 / 테스트벤치 11개 / 자동화 스크립트 14개

---

## 2. Before / After 비교

### Before: 전통적 FPGA 개발 워크플로우

```
[개발자]
   |
   ├── 1. 스펙 분석 및 설계 (수동, 수 시간)
   ├── 2. Verilog 코드 작성 (수동, 수 시간~수 일)
   ├── 3. Vivado 빌드 실행 (수동 클릭, 10~30분 대기)
   ├── 4. 빌드 완료 대기 (화면 감시, 비생산적 시간)
   ├── 5. FPGA 프로그래밍 (수동, Vivado GUI)
   ├── 6. 테스트 실행 (수동 ping, 결과 수동 확인)
   ├── 7. 패킷 분석 (Wireshark 수동 실행, 육안 분석)
   ├── 8. 버그 원인 추정 (경험 의존, 추측 기반)
   ├── 9. 코드 수정 (수동)
   └── 10. 3~9번 반복 (1회당 30분~1시간)
```

**문제점**:
- 빌드 대기 시간에 개발자가 다른 작업으로 전환하면 컨텍스트 스위칭 비용 발생
- 테스트 결과 분석이 주관적이고 체계적이지 않음
- 디버깅이 추측 기반으로 진행되어 불필요한 빌드 반복
- 세션 간 진행 상태 전달이 어려움 (구두 인계, 메모)

### After: AI Agent 자동화 워크플로우

```
[AI Agent (Claude Code)]
   |
   ├── 1. 스펙 분석 → 아키텍처 설계 → 모듈 분해 (자동)
   ├── 2. Verilog RTL 코드 생성 (자동, 시뮬레이션 검증 포함)
   ├── 3. 자동 빌드 스크립트 실행 (Tcl + Bash 파이프라인)
   │       Synthesis → Implementation → Bitstream → Program (원클릭)
   ├── 4. PHY 초기화 + NIC 재시작 (자동)
   ├── 5. 패킷 캡처 + Ping 테스트 (tshark + ping 동시 실행)
   ├── 6. 결과 자동 수집 + 리포트 생성 (collect.py)
   │       타이밍, 리소스, DRC, 전력 → JSON 이력 + 마크다운 대시보드
   ├── 7. 증거 기반 디버깅 (hex dump, tshark 캡처 분석)
   ├── 8. 코드 수정 + 재빌드 (자동 반복)
   └── 9. 세션 상태 자동 인계 (SESSION_STATE.md)
```

**개선 효과**:
- 빌드~테스트~분석 사이클이 **완전 자동**으로 진행
- 개발자는 최종 결과만 확인하면 됨
- 증거 기반 디버깅으로 불필요한 빌드 반복 최소화
- 세션 간 상태가 문서로 자동 인계

---

## 3. 사용한 AI 도구

| 도구 | 용도 | 역할 |
|------|------|------|
| **Claude Code (CLI)** | AI Agent 실행 환경 | RTL 코드 작성, 빌드 실행, 테스트 분석, 버그 수정의 전체 사이클을 자율 수행 |
| **MCP (Memory)** | 프로젝트 메모리 | 세션 간 진행 상태, 확정된 사실, 디버깅 이력을 영구 저장 |
| **MCP (Sequential Thinking)** | 체계적 사고 | 복잡한 디버깅 시 단계별 분석 (가설 → 검증 → 결론) |
| **Agent 분리 체계** | 역할 분리 | 관리 Agent(진단/의사결정)와 개발 Agent(수정/빌드)를 분리하여 반복 방지 |
| **Bash 자동화** | 빌드/테스트 파이프라인 | Vivado 빌드, FPGA 프로그래밍, NIC 재시작, 패킷 캡처 + Ping을 원클릭 실행 |
| **Python 자동화** | 결과 수집/분석 | Vivado 빌드 리포트 파싱, JSON 이력, 마크다운 대시보드 자동 생성 |

---

## 4. 자동화한 업무 목록

### 4.1 RTL 설계 및 코드 생성

| 자동화 항목 | 설명 |
|------------|------|
| 아키텍처 설계 | 시스템 블록도, 모듈 분해, 인터페이스 정의를 AI가 생성 |
| Verilog 코드 작성 | 16개 RTL 모듈 (3,417줄)을 AI가 작성 |
| 테스트벤치 작성 | 11개 시뮬레이션 테스트벤치를 AI가 생성 |
| Python 시뮬레이터 | 사이클 정밀도 MAC TX 시뮬레이터를 AI가 작성하여 빌드 전 검증 |

### 4.2 빌드 자동화

| 스크립트 | 기능 |
|----------|------|
| `auto_build_test.sh` | Synthesis → Impl → Bitstream → Program → NIC 재시작 → Ping 테스트 (4단계 Vivado + 테스트) |
| `fast_build.sh` | 단일 Vivado 세션 증분 빌드 + 테스트 (빠른 반복용) |
| `fast_build.tcl` | Vivado 배치모드 빌드 스크립트 (합성+배치배선+비트스트림+프로그래밍) |
| `program_fpga.tcl` | JTAG를 통한 FPGA 프로그래밍 자동화 |

### 4.3 테스트 자동화

| 스크립트 | 기능 |
|----------|------|
| `full_test.sh` | 통합 테스트: tshark 백그라운드 캡처 + ARP 캐시 삭제 + Ping + 결과 분석 + 리포트 생성 |
| `ping_test.sh` | 간단 Ping 테스트 |
| `capture.sh` | 패킷 캡처 전용 |
| `history.sh` | 테스트 이력 조회 |

### 4.4 결과 수집 및 리포트 자동화

| 스크립트 | 기능 |
|----------|------|
| `collect.py build` | Vivado 빌드 리포트 파싱 (타이밍/리소스/DRC/전력/라우팅) |
| `collect.py test` | 테스트 리포트 파싱 (ARP/ICMP/Ping/Malformed 분석) |
| `collect.py all` | 빌드+테스트 통합 수집 → JSON 이력 + 마크다운 대시보드 갱신 |
| `collect.py history` | 빌드 이력 테이블 출력 (타이밍/리소스 추이 비교) |

### 4.5 디버깅 자동화

| 자동화 항목 | 설명 |
|------------|------|
| 증거 기반 분석 | tshark 패킷 캡처 → hex dump 분석으로 정확한 바이트 위치에서 버그 특정 |
| 의사결정 트리 | SESSION_STATE.md에 확정 사실(F1~Fn)과 미검증 항목을 구조화하여 중복 탐색 방지 |
| 자동 진단 | full_test.sh가 테스트 결과에 따라 자동으로 진단 메시지 생성 (RX 경로/TX 경로/CRC 문제 분류) |
| 세션 인계 | AI가 세션 종료 시 SESSION_STATE.md + 메모리에 현재 상태를 기록하여 다음 세션에서 이어서 작업 |

---

## 5. 프로젝트 결과

### 5.1 최종 성능

| 항목 | 결과 |
|------|------|
| 연속 Ping 테스트 | **300회 성공, 0% 손실** |
| 최소 응답시간 | 0ms |
| 최대 응답시간 | 2ms |
| 평균 응답시간 | < 1ms |
| CRC-32 검증 | 활성 상태에서 정상 동작 |

### 5.2 수정한 버그 (4건, 모두 AI가 분석 및 수정)

| # | 버그 | 원인 | AI 분석 근거 |
|---|------|------|-------------|
| 1 | pkt_parser BRAM byte[0] 미저장 | registered frame_wr_en 타이밍 | tshark hex dump에서 첫 바이트 누락 확인 |
| 2 | arp_responder byte 1 건너뜀 | registered 출력과 ready 신호 불일치 | MAC 바이트 0x22→0x11 위치 추적 |
| 3 | ICMP 경로 미연결 | tx_arbiter 미배선 | ARP는 성공하지만 ICMP만 실패하는 증상 분석 |
| 4 | ICMP 체크섬 off-by-one | non-blocking 할당 타이밍 | Windows "요청 시간 만료" + tshark Reply 확인 → 체크섬 의심 |

### 5.3 빌드 통계

| 항목 | 값 |
|------|-----|
| 총 빌드 횟수 | 약 20회 |
| 타이밍 | WNS=0.17ns (PASS), WHS=0.069ns (PASS) |
| LUT 사용률 | 13,375 / 63,400 (21.1%) |
| FF 사용률 | 32,072 / 126,800 (25.3%) |
| 비트스트림 크기 | 2,663 KB |
| 소비 전력 | 0.424W |

### 5.4 개발 기간 비교 (추정)

| 방식 | 예상 소요 시간 | 설명 |
|------|---------------|------|
| 전통적 수동 개발 | 2~3주 | 코드 작성, 빌드 대기, 수동 테스트, 추측 기반 디버깅 |
| **AI 자동화 개발** | **2일** | AI가 코드 작성~빌드~테스트~디버깅을 자율 반복 |

---

## 6. 프로젝트 구조

```
qjc_final_project/
├── README.md              # 이 문서
├── src/                   # Verilog RTL 소스 (16개 모듈, 3,417줄)
│   ├── top_ping.v         # 탑 모듈 (시스템 통합, TX MUX)
│   ├── rgmii_if.v         # RGMII-GMII 변환 (DDR, IDELAY)
│   ├── eth_mac_rx.v       # MAC 수신 (프리앰블 제거, CRC 검증)
│   ├── eth_mac_tx.v       # MAC 송신 (프리앰블 삽입, CRC 자동 계산)
│   ├── pkt_parser.v       # 패킷 분류기 (ARP/ICMP 분기)
│   ├── arp_responder.v    # ARP Reply 생성
│   ├── icmp_responder.v   # ICMP Echo Reply 생성 (BRAM 파이프라인)
│   ├── crc32.v            # IEEE 802.3 CRC-32 계산기
│   ├── ip_checksum.v      # IP 헤더 체크섬 계산기
│   ├── clk_gen.v          # MMCM 클럭 생성 (125/200MHz)
│   ├── mdio_init.v        # PHY 초기화 (MDIO 설정)
│   ├── reset_sync.v       # 클럭 도메인 리셋 동기화
│   └── ...                # 진단/테스트용 모듈 (4개)
├── sim/                   # 시뮬레이션 테스트벤치 (11개) + Python 시뮬레이터 (2개)
├── scripts/               # 빌드/테스트 자동화 스크립트
│   ├── auto_build_test.sh # 원클릭 빌드+테스트 파이프라인
│   ├── fast_build.sh      # 빠른 증분 빌드+테스트
│   ├── fast_build.tcl     # Vivado 배치모드 빌드
│   ├── collect.py         # 빌드/테스트 결과 자동 수집기
│   └── ...                # 개별 빌드 단계 스크립트 (6개)
├── test/                  # 테스트 스크립트 및 결과
│   ├── full_test.sh       # 통합 테스트 (캡처+ping+분석+리포트)
│   ├── ping_test.sh       # Ping 테스트
│   └── results/           # 테스트 캡처 파일 (45+ pcapng)
├── constrs/               # FPGA 핀 배치 및 타이밍 제약 (XDC)
├── docs/                  # 개발 문서
│   ├── dev_report.md      # 개발 보고서 (아키텍처, 버그, 교훈)
│   └── SESSION_STATE.md   # AI 세션 인계 문서
└── reports/               # 빌드 리포트 및 대시보드
    ├── dashboard.md       # 최신 빌드 현황 대시보드
    ├── history.json       # 빌드 이력 (11건, 타이밍/리소스 추이)
    └── build_001~011.md   # 개별 빌드 리포트
```

---

## 7. 시스템 아키텍처

```
PC (192.168.1.100)                    AX7103 FPGA (192.168.1.10)
     |                                       |
     |  --- Ethernet 1Gbps (RGMII) ---      |
     |                                       |
                                     +------------------+
                                     |    top_ping.v    |
                                     |                  |
                          RX Path:   |  rgmii_if (DDR)  |
                          ---------> |  eth_mac_rx      |
                                     |  pkt_parser      |
                                     |    |         |   |
                                     |  ARP?     ICMP?  |
                                     |    |         |   |
                          TX Path:   | arp_resp  icmp_  |
                          <--------- |           resp   |
                                     |    \       /     |
                                     |   TX MUX (pri)   |
                                     |  eth_mac_tx      |
                                     |  rgmii_if (DDR)  |
                                     +------------------+
```

---

## 8. AI 자동화 파이프라인 상세

### 빌드-테스트 자동 사이클

```
[AI Agent]
    |
    v
[auto_build_test.sh] ─────────────────────────────────────────────┐
    |                                                               |
    ├── [1] run_synth.tcl      → Vivado Synthesis                 |
    ├── [2] run_impl.tcl       → Vivado Place & Route             |
    ├── [3] gen_bitstream.tcl  → Bitstream 생성                    |
    ├── [4] program_fpga.tcl   → JTAG 프로그래밍                   |
    ├── [5] PHY 초기화 대기 (3초)                                   |
    ├── [6] NIC 재시작 (100Mbps → 1Gbps 복구)                     |
    ├── [7] tshark 백그라운드 캡처 시작                              |
    ├── [8] ARP 캐시 삭제 + Ping 실행                               |
    ├── [9] 패킷 분석 (ARP Reply/ICMP Reply/Malformed 자동 판정)    |
    └── [10] 결과 출력 (PASS/PARTIAL/FAIL)                         |
                                                                    |
    ← 실패 시 AI가 분석하여 코드 수정 후 재실행 ────────────────────┘
```

### 결과 수집 파이프라인

```
[collect.py]
    |
    ├── Vivado 리포트 파싱
    │   ├── 타이밍 (WNS/WHS/WPWS)
    │   ├── 리소스 (LUT/FF/BRAM/DSP)
    │   ├── DRC (Error/Warning)
    │   ├── 전력 (Total/Dynamic/Static)
    │   └── 라우팅 상태
    |
    ├── 테스트 리포트 파싱
    │   ├── ARP Reply 수
    │   ├── ICMP Reply 수
    │   ├── Ping 성공/실패
    │   └── Malformed 프레임
    |
    └── 출력
        ├── reports/build_NNN.md   (개별 빌드 리포트)
        ├── reports/dashboard.md   (현황 대시보드)
        └── reports/history.json   (JSON 이력 + 이전 빌드 대비 변화)
```

---

## 9. 핵심 교훈

1. **AI Agent의 강점은 반복 작업 자동화**: FPGA 빌드(10~30분)를 기다리는 동안 AI가 다음 수정 사항을 준비하고, 빌드 완료 즉시 테스트를 실행하여 유휴 시간을 제거한다.

2. **증거 기반 디버깅의 중요성**: AI가 추측 기반으로 7회 빌드를 낭비한 경험 이후, tshark hex dump 등 실측 데이터를 먼저 확인한 뒤 수정 방향을 결정하는 원칙을 수립했다.

3. **Agent 역할 분리**: 관리 Agent(진단/의사결정/기록)와 개발 Agent(코드 수정/빌드/테스트)를 분리하여, 이미 확정된 사실을 재검증하는 불필요한 반복을 방지했다.

4. **세션 인계 자동화**: SESSION_STATE.md에 확정된 사실, 미검증 항목, 의사결정 트리를 구조화하여 세션이 바뀌어도 작업을 이어서 진행할 수 있다.

---

## 10. 실행 방법

### 빌드 + 테스트 (원클릭)
```bash
bash scripts/auto_build_test.sh
```

### 빠른 증분 빌드 + 테스트
```bash
bash scripts/fast_build.sh
```

### 통합 테스트만 실행
```bash
bash test/full_test.sh <인터페이스번호>
```

### 빌드 결과 수집
```bash
python scripts/collect.py all      # 빌드+테스트 통합 수집
python scripts/collect.py history  # 이력 조회
```
