#!/usr/bin/env python3
"""
collect.py - FPGA 빌드/테스트 결과 자동 수집기

사용법:
    python scripts/collect.py build          # Vivado 빌드 결과 수집
    python scripts/collect.py test           # 테스트 결과 수집
    python scripts/collect.py all            # 빌드 + 테스트 통합
    python scripts/collect.py history [N]    # 이력 조회 (최근 N건)
"""

import argparse
import json
import os
import re
import sys
from datetime import datetime
from pathlib import Path

# 프로젝트 루트 (scripts/ 상위)
PROJECT_ROOT = Path(__file__).resolve().parent.parent
IMPL_DIR = PROJECT_ROOT / "vivado_proj" / "ax7103_ping.runs" / "impl_1"
SYNTH_DIR = PROJECT_ROOT / "vivado_proj" / "ax7103_ping.runs" / "synth_1"
TEST_RESULTS_DIR = PROJECT_ROOT / "test" / "results"
REPORTS_DIR = PROJECT_ROOT / "reports"
HISTORY_FILE = REPORTS_DIR / "history.json"


# ---------------------------------------------------------------------------
# 파서 함수
# ---------------------------------------------------------------------------

def parse_timing(rpt_path):
    """타이밍 리포트에서 WNS/TNS/WHS/THS/WPWS/TPWS 추출"""
    result = {
        "wns": None, "tns": None, "whs": None, "ths": None,
        "wpws": None, "tpws": None, "constraints_met": None
    }
    if not rpt_path.exists():
        return result

    text = rpt_path.read_text(encoding="utf-8", errors="replace")

    # "Design Timing Summary" 섹션의 데이터 행 파싱
    # 헤더: WNS(ns) TNS(ns) ... WHS(ns) THS(ns) ... WPWS(ns) TPWS(ns) ...
    # 구분: ------- ------- ...
    # 데이터:  0.383   0.000 ...   0.076   0.000 ...   0.264    0.000 ...
    in_summary = False
    dash_count = 0
    for line in text.splitlines():
        if "Design Timing Summary" in line:
            in_summary = True
            dash_count = 0
            continue
        if in_summary:
            stripped = line.strip()
            if stripped.startswith("-------"):
                dash_count += 1
                continue
            if dash_count >= 1 and stripped and not stripped.startswith("WNS"):
                vals = stripped.split()
                if len(vals) >= 10:
                    try:
                        result["wns"] = float(vals[0])
                        result["tns"] = float(vals[1])
                        result["whs"] = float(vals[4])
                        result["ths"] = float(vals[5])
                        result["wpws"] = float(vals[8])
                        result["tpws"] = float(vals[9])
                    except (ValueError, IndexError):
                        pass
                break

    # "All user specified timing constraints are met." 확인
    result["constraints_met"] = "All user specified timing constraints are met" in text

    return result


def parse_utilization(rpt_path):
    """리소스 사용량 리포트에서 LUT/FF/BRAM/DSP 추출"""
    result = {}
    if not rpt_path.exists():
        return result

    text = rpt_path.read_text(encoding="utf-8", errors="replace")

    # | Slice LUTs  |  6770 |     0 |          0 |     63400 | 10.68 |
    # 컬럼: Site Type | Used | Fixed | Prohibited | Available | Util%
    patterns = {
        "lut": r"\|\s*Slice LUTs\s*\|\s*(\d+)\s*\|\s*\d+\s*\|\s*\d+\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|",
        "ff": r"\|\s*Slice Registers\s*\|\s*(\d+)\s*\|\s*\d+\s*\|\s*\d+\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|",
        "bram": r"\|\s*Block RAM Tile\s*\|\s*([\d.]+)\s*\|\s*\d+\s*\|\s*\d+\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|",
        "dsp": r"\|\s*DSPs\s*\|\s*(\d+)\s*\|\s*\d+\s*\|\s*\d+\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|",
    }

    for key, pattern in patterns.items():
        m = re.search(pattern, text)
        if m:
            result[key] = {
                "used": float(m.group(1)),
                "available": int(m.group(2)),
                "pct": float(m.group(3)),
            }

    return result


def parse_drc(rpt_path):
    """DRC 리포트에서 위반 건수 추출"""
    result = {"errors": 0, "critical_warnings": 0, "warnings": 0, "checks": 0, "details": []}
    if not rpt_path.exists():
        return result

    text = rpt_path.read_text(encoding="utf-8", errors="replace")

    # | RPBF-3 | Warning  | IO port buffering is incomplete | 1      |
    for m in re.finditer(
        r"\|\s*(\S+)\s*\|\s*(Error|Critical Warning|Warning|Advisory|Info)\s*\|\s*(.+?)\s*\|\s*(\d+)\s*\|",
        text
    ):
        severity = m.group(2)
        count = int(m.group(4))
        if severity == "Error":
            result["errors"] += count
        elif severity == "Critical Warning":
            result["critical_warnings"] += count
        elif severity == "Warning":
            result["warnings"] += count
        result["checks"] += count
        result["details"].append({
            "rule": m.group(1),
            "severity": severity,
            "description": m.group(3).strip(),
            "count": count,
        })

    return result


def parse_power(rpt_path):
    """전력 리포트에서 Total/Dynamic/Static 추출"""
    result = {"total": None, "dynamic": None, "static": None}
    if not rpt_path.exists():
        return result

    text = rpt_path.read_text(encoding="utf-8", errors="replace")

    patterns = {
        "total": r"\|\s*Total On-Chip Power \(W\)\s*\|\s*([\d.]+)",
        "dynamic": r"\|\s*Dynamic \(W\)\s*\|\s*([\d.]+)",
        "static": r"\|\s*Device Static \(W\)\s*\|\s*([\d.]+)",
    }
    for key, pattern in patterns.items():
        m = re.search(pattern, text)
        if m:
            result[key] = float(m.group(1))

    return result


def parse_route_status(rpt_path):
    """라우팅 상태 리포트에서 오류 수 추출"""
    result = {"routing_errors": 0, "fully_routed": 0, "routable": 0}
    if not rpt_path.exists():
        return result

    text = rpt_path.read_text(encoding="utf-8", errors="replace")

    m = re.search(r"# of nets with routing errors\.*\s*:\s*(\d+)", text)
    if m:
        result["routing_errors"] = int(m.group(1))

    m = re.search(r"# of fully routed nets\.*\s*:\s*(\d+)", text)
    if m:
        result["fully_routed"] = int(m.group(1))

    m = re.search(r"# of routable nets\.*\s*:\s*(\d+)", text)
    if m:
        result["routable"] = int(m.group(1))

    return result


def parse_build_log(log_path):
    """runme.log에서 Info/Warning/CritWarn/Error 카운트 및 타임스탬프 추출"""
    result = {
        "infos": 0, "warnings": 0, "critical_warnings": 0, "errors": 0,
        "build_time": None, "vivado_exit": None,
    }
    if not log_path.exists():
        return result

    text = log_path.read_text(encoding="utf-8", errors="replace")

    # "134 Infos, 1 Warnings, 0 Critical Warnings and 0 Errors encountered."
    # 여러 단계의 요약이 있으므로 마지막 매칭 사용
    matches = re.findall(
        r"(\d+)\s+Infos?,\s*(\d+)\s+Warnings?,\s*(\d+)\s+Critical Warnings?\s+and\s+(\d+)\s+Errors?",
        text
    )
    if matches:
        m = matches[-1]
        result["infos"] = int(m[0])
        result["warnings"] = int(m[1])
        result["critical_warnings"] = int(m[2])
        result["errors"] = int(m[3])

    # "Exiting Vivado at Sat Mar 21 02:18:18 2026..."
    m = re.search(r"Exiting Vivado at (.+?)\.\.\.", text)
    if m:
        result["vivado_exit"] = m.group(1).strip()

    # "write_bitstream completed successfully"
    result["bitstream_success"] = "write_bitstream completed successfully" in text

    return result


def check_bitstream(bit_path):
    """비트스트림 파일 존재 여부 및 메타데이터"""
    result = {"exists": False, "size_kb": 0, "mtime": None}
    if bit_path.exists():
        stat = bit_path.stat()
        result["exists"] = True
        result["size_kb"] = round(stat.st_size / 1024)
        result["mtime"] = datetime.fromtimestamp(stat.st_mtime).isoformat()
    return result


# ---------------------------------------------------------------------------
# 빌드 수집
# ---------------------------------------------------------------------------

def collect_build():
    """Vivado 빌드 결과 전체 수집"""
    timing = parse_timing(IMPL_DIR / "top_ping_timing_summary_routed.rpt")
    utilization = parse_utilization(IMPL_DIR / "top_ping_utilization_placed.rpt")
    drc = parse_drc(IMPL_DIR / "top_ping_drc_routed.rpt")
    power = parse_power(IMPL_DIR / "top_ping_power_routed.rpt")
    route = parse_route_status(IMPL_DIR / "top_ping_route_status.rpt")
    log = parse_build_log(IMPL_DIR / "runme.log")
    bitstream = check_bitstream(IMPL_DIR / "top_ping.bit")

    # 판정
    timing_pass = (
        timing["wns"] is not None
        and timing["whs"] is not None
        and timing["wns"] >= 0
        and timing["whs"] >= 0
    )
    drc_pass = drc["errors"] == 0 and drc["critical_warnings"] == 0
    route_pass = route["routing_errors"] == 0
    log_pass = log["errors"] == 0 and log["critical_warnings"] == 0
    build_pass = timing_pass and drc_pass and route_pass and log_pass and bitstream["exists"]

    return {
        "timestamp": datetime.now().isoformat(),
        "timing": timing,
        "utilization": utilization,
        "drc": drc,
        "power": power,
        "route": route,
        "log": log,
        "bitstream": bitstream,
        "verdict": {
            "timing": "PASS" if timing_pass else "FAIL",
            "drc": "PASS" if drc_pass else "FAIL",
            "route": "PASS" if route_pass else "FAIL",
            "log": "PASS" if log_pass else "FAIL",
            "bitstream": "OK" if bitstream["exists"] else "MISSING",
            "overall": "PASS" if build_pass else "FAIL",
        },
    }


# ---------------------------------------------------------------------------
# 테스트 수집
# ---------------------------------------------------------------------------

def parse_test_report(md_path):
    """test/results/report_*.md 파싱"""
    result = {
        "verdict": None,
        "arp_reply": 0, "icmp_reply": 0,
        "arp_request": 0, "icmp_request": 0,
        "total_frames": 0, "malformed": 0, "fpga_tx": 0,
        "ping_sent": 0, "ping_recv": 0, "ping_lost": 0,
        "report_file": md_path.name,
    }
    if not md_path.exists():
        return result

    text = md_path.read_text(encoding="utf-8", errors="replace")

    # **종합 판정** | **PASS** or **FAIL** or **PARTIAL ...**
    m = re.search(r"\*\*종합 판정\*\*\s*\|\s*\*\*(.+?)\*\*", text)
    if m:
        result["verdict"] = m.group(1).strip()

    # 패킷 분석 표 파싱
    field_map = {
        "ARP Reply": "arp_reply",
        "ARP Request": "arp_request",
        "ICMP Echo Reply": "icmp_reply",
        "ICMP Echo Request": "icmp_request",
        "전체 프레임": "total_frames",
        "Malformed": "malformed",
        "FPGA TX": "fpga_tx",
    }
    for label, key in field_map.items():
        m = re.search(rf"\|\s*{re.escape(label)}.*?\|\s*(\d+)", text)
        if m:
            result[key] = int(m.group(1))

    # Ping 결과
    for label, key in [("전송", "ping_sent"), ("수신", "ping_recv"), ("손실", "ping_lost")]:
        m = re.search(rf"\|\s*{label}\s*\|\s*(\d+)", text)
        if m:
            result[key] = int(m.group(1))

    return result


def collect_test():
    """최신 테스트 리포트 수집"""
    if not TEST_RESULTS_DIR.exists():
        return None

    reports = sorted(TEST_RESULTS_DIR.glob("report_*.md"))
    if not reports:
        return None

    latest = reports[-1]
    return parse_test_report(latest)


# ---------------------------------------------------------------------------
# 이력 관리
# ---------------------------------------------------------------------------

def load_history():
    """history.json 로드"""
    if HISTORY_FILE.exists():
        return json.loads(HISTORY_FILE.read_text(encoding="utf-8"))
    return []


def save_history(records):
    """history.json 저장"""
    REPORTS_DIR.mkdir(parents=True, exist_ok=True)
    HISTORY_FILE.write_text(
        json.dumps(records, indent=2, ensure_ascii=False),
        encoding="utf-8"
    )


def next_build_id(history):
    """다음 빌드 ID"""
    if not history:
        return 1
    return max(r.get("build_id", 0) for r in history) + 1


def compute_delta(current, previous):
    """이전 빌드와 비교"""
    if not previous:
        return None

    delta = {}
    # 타이밍
    for key in ["wns", "whs", "wpws"]:
        cur = current.get("timing", {}).get(key)
        prev = previous.get("timing", {}).get(key)
        if cur is not None and prev is not None:
            delta[key] = round(cur - prev, 3)

    # 리소스
    for key in ["lut", "ff", "bram", "dsp"]:
        cur = current.get("utilization", {}).get(key, {}).get("used")
        prev = previous.get("utilization", {}).get(key, {}).get("used")
        if cur is not None and prev is not None:
            delta[key] = cur - prev

    # 전력
    cur_p = current.get("power", {}).get("total")
    prev_p = previous.get("power", {}).get("total")
    if cur_p is not None and prev_p is not None:
        delta["power"] = round(cur_p - prev_p, 3)

    return delta


# ---------------------------------------------------------------------------
# 리포트 렌더링
# ---------------------------------------------------------------------------

def _verdict_mark(v):
    return v if v == "PASS" or v == "OK" else f"**{v}**"


def render_build_report(data, build_id, delta=None):
    """빌드 결과 마크다운 리포트"""
    t = data["timing"]
    u = data["utilization"]
    d = data["drc"]
    p = data["power"]
    r = data["route"]
    lg = data["log"]
    bs = data["bitstream"]
    v = data["verdict"]

    lines = [
        f"# AX7103 Ping - Build #{build_id:03d}",
        "",
        f"> {data['timestamp'][:19]} | collect.py",
        "",
        "## 빌드 판정",
        "",
        f"**{v['overall']}**",
        "",
        "## 타이밍",
        "",
        "| 항목 | 값 | 판정 |",
        "|------|---|------|",
        f"| WNS (Setup) | {t['wns']} ns | {_verdict_mark(v['timing'])} |",
        f"| WHS (Hold) | {t['whs']} ns | {_verdict_mark(v['timing'])} |",
        f"| WPWS (Pulse Width) | {t['wpws']} ns | - |",
        f"| 제약 충족 | {'Yes' if t['constraints_met'] else 'No'} | - |",
        "",
        "## 리소스",
        "",
        "| 항목 | Used | Available | Util% |",
        "|------|------|-----------|-------|",
    ]

    for key, label in [("lut", "LUT"), ("ff", "FF"), ("bram", "BRAM"), ("dsp", "DSP")]:
        if key in u:
            lines.append(
                f"| {label} | {u[key]['used']:,g} | {u[key]['available']:,} | {u[key]['pct']}% |"
            )

    lines += [
        "",
        "## 검증",
        "",
        "| 항목 | 값 | 판정 |",
        "|------|---|------|",
        f"| DRC | {d['errors']} Error, {d['warnings']} Warning | {_verdict_mark(v['drc'])} |",
        f"| 라우팅 오류 | {r['routing_errors']} | {_verdict_mark(v['route'])} |",
        f"| 빌드 로그 | {lg['errors']} Error, {lg['critical_warnings']} CritWarn, {lg['warnings']} Warn | {_verdict_mark(v['log'])} |",
        f"| 비트스트림 | {'top_ping.bit (' + str(bs['size_kb']) + ' KB)' if bs['exists'] else 'MISSING'} | {_verdict_mark(v['bitstream'])} |",
    ]

    if p["total"] is not None:
        lines += [
            "",
            "## 전력",
            "",
            "| 항목 | 값 |",
            "|------|---|",
            f"| Total | {p['total']} W |",
            f"| Dynamic | {p['dynamic']} W |",
            f"| Static | {p['static']} W |",
        ]

    if delta:
        lines += [
            "",
            f"## 이전 빌드 대비 변화 (#{build_id - 1:03d} -> #{build_id:03d})",
            "",
            "| 항목 | 변화 |",
            "|------|------|",
        ]
        labels = {
            "wns": "WNS", "whs": "WHS", "wpws": "WPWS",
            "lut": "LUT", "ff": "FF", "bram": "BRAM", "dsp": "DSP",
            "power": "전력(W)",
        }
        for key, label in labels.items():
            if key in delta:
                val = delta[key]
                sign = "+" if val > 0 else ""
                lines.append(f"| {label} | {sign}{val} |")

    lines += ["", f"*생성: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}*"]
    return "\n".join(lines)


def render_dashboard(build_data, build_id, test_data=None, delta=None):
    """통합 대시보드"""
    lines = [
        "# AX7103 Ping - Dashboard",
        "",
        f"> Build #{build_id:03d} | {build_data['timestamp'][:19]}",
        "",
    ]

    # 빌드 요약
    t = build_data["timing"]
    u = build_data["utilization"]
    v = build_data["verdict"]

    lines += [
        "## 빌드",
        "",
        f"**{v['overall']}**",
        "",
        "| 항목 | 값 | 판정 |",
        "|------|---|------|",
        f"| WNS | {t['wns']} ns | {_verdict_mark(v['timing'])} |",
        f"| WHS | {t['whs']} ns | {_verdict_mark(v['timing'])} |",
    ]
    for key, label in [("lut", "LUT"), ("ff", "FF")]:
        if key in u:
            lines.append(f"| {label} | {u[key]['used']:,g} / {u[key]['available']:,} ({u[key]['pct']}%) | - |")
    lines.append(f"| 비트스트림 | {build_data['bitstream']['size_kb']} KB | {_verdict_mark(v['bitstream'])} |")

    # 테스트 요약
    if test_data:
        tv = test_data.get("verdict", "N/A")
        lines += [
            "",
            "## 테스트",
            "",
            f"**{tv}**",
            "",
            "| 항목 | 값 |",
            "|------|---|",
            f"| ARP Reply | {test_data['arp_reply']} |",
            f"| ICMP Reply | {test_data['icmp_reply']} |",
            f"| Ping | {test_data['ping_sent']}/{test_data['ping_recv']}/{test_data['ping_lost']} (송/수/손) |",
            f"| Malformed | {test_data['malformed']} |",
        ]
    else:
        lines += ["", "## 테스트", "", "테스트 결과 없음 (`test/full_test.sh` 실행 후 `collect.py test` 실행)"]

    # delta
    if delta:
        lines += [
            "",
            "## 변화",
            "",
            "| 항목 | 변화 |",
            "|------|------|",
        ]
        for key, label in [("wns", "WNS"), ("lut", "LUT"), ("ff", "FF"), ("power", "전력")]:
            if key in delta:
                val = delta[key]
                sign = "+" if val > 0 else ""
                lines.append(f"| {label} | {sign}{val} |")

    lines += ["", f"*{datetime.now().strftime('%Y-%m-%d %H:%M:%S')}*"]
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# 커맨드
# ---------------------------------------------------------------------------

def cmd_build():
    """빌드 결과 수집 커맨드"""
    if not IMPL_DIR.exists():
        print(f"[ERROR] impl_1 디렉토리 없음: {IMPL_DIR}")
        return 1

    build_data = collect_build()
    history = load_history()
    build_id = next_build_id(history)

    prev = history[-1] if history else None
    delta = compute_delta(build_data, prev)

    # 빌드 리포트 저장
    report_md = render_build_report(build_data, build_id, delta)
    report_path = REPORTS_DIR / f"build_{build_id:03d}.md"
    REPORTS_DIR.mkdir(parents=True, exist_ok=True)
    report_path.write_text(report_md, encoding="utf-8")

    # 이력 추가
    record = {
        "build_id": build_id,
        "timestamp": build_data["timestamp"],
        "timing": build_data["timing"],
        "utilization": build_data["utilization"],
        "drc": {k: v for k, v in build_data["drc"].items() if k != "details"},
        "power": build_data["power"],
        "route": build_data["route"],
        "log": build_data["log"],
        "bitstream": build_data["bitstream"],
        "verdict": build_data["verdict"],
    }
    history.append(record)
    save_history(history)

    # 콘솔 출력
    v = build_data["verdict"]
    print(f"[BUILD #{build_id:03d}] {v['overall']}")
    print(f"  타이밍: WNS={build_data['timing']['wns']}ns WHS={build_data['timing']['whs']}ns ({v['timing']})")
    u = build_data["utilization"]
    if "lut" in u:
        print(f"  리소스: LUT={u['lut']['used']:,g} ({u['lut']['pct']}%) FF={u['ff']['used']:,g} ({u['ff']['pct']}%)")
    print(f"  DRC: {build_data['drc']['errors']}E/{build_data['drc']['warnings']}W ({v['drc']})")
    print(f"  비트스트림: {build_data['bitstream']['size_kb']}KB ({v['bitstream']})")
    if delta:
        parts = []
        if "wns" in delta:
            parts.append(f"WNS {'+' if delta['wns'] > 0 else ''}{delta['wns']}")
        if "lut" in delta:
            parts.append(f"LUT {'+' if delta['lut'] > 0 else ''}{int(delta['lut'])}")
        if parts:
            print(f"  변화: {', '.join(parts)}")
    print(f"  리포트: {report_path}")
    return 0


def cmd_test():
    """테스트 결과 수집 커맨드"""
    test_data = collect_test()
    if not test_data:
        print("[INFO] 테스트 결과 없음. test/full_test.sh 실행 후 재시도하세요.")
        return 1

    # 이력에 테스트 결과 추가 (최신 빌드에 연결)
    history = load_history()
    if history:
        history[-1]["test"] = test_data
        save_history(history)

    print(f"[TEST] {test_data['verdict']}")
    print(f"  ARP Reply: {test_data['arp_reply']}, ICMP Reply: {test_data['icmp_reply']}")
    print(f"  Ping: {test_data['ping_sent']}/{test_data['ping_recv']}/{test_data['ping_lost']} (송/수/손)")
    if test_data["malformed"] > 0:
        print(f"  Malformed: {test_data['malformed']} (WARN)")
    print(f"  소스: {test_data['report_file']}")
    return 0


def cmd_all():
    """빌드 + 테스트 통합 수집"""
    ret = cmd_build()

    test_data = collect_test()
    if test_data:
        history = load_history()
        if history:
            history[-1]["test"] = test_data
            save_history(history)
        print()
        print(f"[TEST] {test_data['verdict']}")
        print(f"  ARP: {test_data['arp_reply']}, ICMP: {test_data['icmp_reply']}")

    # 대시보드 갱신
    history = load_history()
    if history:
        latest = history[-1]
        build_data = collect_build()
        build_id = latest["build_id"]
        prev = history[-2] if len(history) >= 2 else None
        delta = compute_delta(build_data, prev)
        dashboard = render_dashboard(build_data, build_id, test_data, delta)
        dashboard_path = REPORTS_DIR / "dashboard.md"
        dashboard_path.write_text(dashboard, encoding="utf-8")
        print(f"\n  대시보드: {dashboard_path}")

    return ret


def cmd_history(n=None):
    """이력 조회"""
    history = load_history()
    if not history:
        print("[INFO] 이력 없음.")
        return 0

    records = history[-n:] if n else history

    print(f"{'ID':>4} | {'날짜':^19} | {'판정':^6} | {'WNS':>7} | {'WHS':>7} | {'LUT':>8} | {'FF':>8} | {'테스트':^10}")
    print("-" * 90)
    for r in records:
        t = r.get("timing", {})
        u = r.get("utilization", {})
        v = r.get("verdict", {})
        test = r.get("test", {})
        wns = f"{t.get('wns', '?'):>7}" if t.get("wns") is not None else "      ?"
        whs = f"{t.get('whs', '?'):>7}" if t.get("whs") is not None else "      ?"
        lut_val = u.get("lut", {}).get("used")
        lut = f"{int(lut_val):>8}" if lut_val is not None else "       ?"
        ff_val = u.get("ff", {}).get("used")
        ff = f"{int(ff_val):>8}" if ff_val is not None else "       ?"
        tv = test.get("verdict", "-") if test else "-"
        print(f"{r['build_id']:>4} | {r['timestamp'][:19]} | {v.get('overall', '?'):^6} | {wns} | {whs} | {lut} | {ff} | {tv:^10}")

    return 0


# ---------------------------------------------------------------------------
# 메인
# ---------------------------------------------------------------------------

def main():
    # Windows 콘솔 UTF-8 출력
    if sys.platform == "win32":
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")

    parser = argparse.ArgumentParser(description="FPGA 빌드/테스트 결과 수집기")
    parser.add_argument("command", choices=["build", "test", "all", "history"],
                        help="수집 명령: build, test, all, history")
    parser.add_argument("args", nargs="*", help="추가 인수 (history N)")

    args = parser.parse_args()

    if args.command == "build":
        return cmd_build()
    elif args.command == "test":
        return cmd_test()
    elif args.command == "all":
        return cmd_all()
    elif args.command == "history":
        n = int(args.args[0]) if args.args else None
        return cmd_history(n)


if __name__ == "__main__":
    sys.exit(main() or 0)
