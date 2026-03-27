# FPGA 개발 자동화 프로젝트

## 개요
- 프로젝트명: FPGA 개발 자동화 - AI Agent 기반 빌드/테스트/디버깅 파이프라인
- 제출: 퀀텀점프클럽 특이점 빌더스 최종 프로젝트
- 작업 디렉토리: C:\Study

## 기술 환경
- OS: Windows + Git Bash (MINGW)
- FPGA: ALINX AX7103 (Xilinx Artix-7 XC7A100T)
- 도구: Vivado 2025.1, tshark (Wireshark)
- 문서 언어: 한국어
- 코드 주석: 한국어

## 디렉토리 구조
```
Study/
├── CLAUDE.md          # 프로젝트 설정
├── README.md          # 최종 프로젝트 제출 문서
├── src/               # Verilog RTL 소스 (16개 모듈)
├── sim/               # 시뮬레이션 테스트벤치 + Python 시뮬레이터
├── scripts/           # 빌드/테스트 자동화 스크립트
├── test/              # 테스트 스크립트 및 결과
├── constrs/           # FPGA 핀 배치/타이밍 제약 (XDC)
├── docs/              # 개발 문서
└── reports/           # 빌드 리포트 및 대시보드
```

## 규칙
- RTL 소스 수정 시 시뮬레이션으로 먼저 검증
- 빌드 자동화 스크립트(auto_build_test.sh, fast_build.sh) 활용
- 테스트 결과는 collect.py로 수집하여 이력 관리
- 증거 기반 디버깅: tshark hex dump 등 실측 데이터 먼저 확인
