#!/usr/bin/env python3
"""eth_mac_tx FSM 사이클 정밀 시뮬레이션 - tx_raw_test와 비교"""

def calc_crc32(c, d):
    """crc32.v calc_crc32 함수 1:1 변환"""
    nxt = [0]*32
    nxt[ 0] = ((c>> 2)&1) ^ ((c>> 8)&1) ^ ((d>> 2)&1)
    nxt[ 1] = ((c>> 0)&1) ^ ((c>> 3)&1) ^ ((c>> 9)&1) ^ ((d>> 0)&1) ^ ((d>> 3)&1)
    nxt[ 2] = ((c>> 0)&1) ^ ((c>> 1)&1) ^ ((c>> 4)&1) ^ ((c>>10)&1) ^ ((d>> 0)&1) ^ ((d>> 1)&1) ^ ((d>> 4)&1)
    nxt[ 3] = ((c>> 1)&1) ^ ((c>> 2)&1) ^ ((c>> 5)&1) ^ ((c>>11)&1) ^ ((d>> 1)&1) ^ ((d>> 2)&1) ^ ((d>> 5)&1)
    nxt[ 4] = ((c>> 0)&1) ^ ((c>> 2)&1) ^ ((c>> 3)&1) ^ ((c>> 6)&1) ^ ((c>>12)&1) ^ ((d>> 0)&1) ^ ((d>> 2)&1) ^ ((d>> 3)&1) ^ ((d>> 6)&1)
    nxt[ 5] = ((c>> 1)&1) ^ ((c>> 3)&1) ^ ((c>> 4)&1) ^ ((c>> 7)&1) ^ ((c>>13)&1) ^ ((d>> 1)&1) ^ ((d>> 3)&1) ^ ((d>> 4)&1) ^ ((d>> 7)&1)
    nxt[ 6] = ((c>> 4)&1) ^ ((c>> 5)&1) ^ ((c>>14)&1) ^ ((d>> 4)&1) ^ ((d>> 5)&1)
    nxt[ 7] = ((c>> 0)&1) ^ ((c>> 5)&1) ^ ((c>> 6)&1) ^ ((c>>15)&1) ^ ((d>> 0)&1) ^ ((d>> 5)&1) ^ ((d>> 6)&1)
    nxt[ 8] = ((c>> 1)&1) ^ ((c>> 6)&1) ^ ((c>> 7)&1) ^ ((c>>16)&1) ^ ((d>> 1)&1) ^ ((d>> 6)&1) ^ ((d>> 7)&1)
    nxt[ 9] = ((c>> 7)&1) ^ ((c>>17)&1) ^ ((d>> 7)&1)
    nxt[10] = ((c>> 2)&1) ^ ((c>>18)&1) ^ ((d>> 2)&1)
    nxt[11] = ((c>> 3)&1) ^ ((c>>19)&1) ^ ((d>> 3)&1)
    nxt[12] = ((c>> 0)&1) ^ ((c>> 4)&1) ^ ((c>>20)&1) ^ ((d>> 0)&1) ^ ((d>> 4)&1)
    nxt[13] = ((c>> 0)&1) ^ ((c>> 1)&1) ^ ((c>> 5)&1) ^ ((c>>21)&1) ^ ((d>> 0)&1) ^ ((d>> 1)&1) ^ ((d>> 5)&1)
    nxt[14] = ((c>> 1)&1) ^ ((c>> 2)&1) ^ ((c>> 6)&1) ^ ((c>>22)&1) ^ ((d>> 1)&1) ^ ((d>> 2)&1) ^ ((d>> 6)&1)
    nxt[15] = ((c>> 2)&1) ^ ((c>> 3)&1) ^ ((c>> 7)&1) ^ ((c>>23)&1) ^ ((d>> 2)&1) ^ ((d>> 3)&1) ^ ((d>> 7)&1)
    nxt[16] = ((c>> 0)&1) ^ ((c>> 2)&1) ^ ((c>> 3)&1) ^ ((c>> 4)&1) ^ ((c>>24)&1) ^ ((d>> 0)&1) ^ ((d>> 2)&1) ^ ((d>> 3)&1) ^ ((d>> 4)&1)
    nxt[17] = ((c>> 0)&1) ^ ((c>> 1)&1) ^ ((c>> 3)&1) ^ ((c>> 4)&1) ^ ((c>> 5)&1) ^ ((c>>25)&1) ^ ((d>> 0)&1) ^ ((d>> 1)&1) ^ ((d>> 3)&1) ^ ((d>> 4)&1) ^ ((d>> 5)&1)
    nxt[18] = ((c>> 0)&1) ^ ((c>> 1)&1) ^ ((c>> 2)&1) ^ ((c>> 4)&1) ^ ((c>> 5)&1) ^ ((c>> 6)&1) ^ ((c>>26)&1) ^ ((d>> 0)&1) ^ ((d>> 1)&1) ^ ((d>> 2)&1) ^ ((d>> 4)&1) ^ ((d>> 5)&1) ^ ((d>> 6)&1)
    nxt[19] = ((c>> 1)&1) ^ ((c>> 2)&1) ^ ((c>> 3)&1) ^ ((c>> 5)&1) ^ ((c>> 6)&1) ^ ((c>> 7)&1) ^ ((c>>27)&1) ^ ((d>> 1)&1) ^ ((d>> 2)&1) ^ ((d>> 3)&1) ^ ((d>> 5)&1) ^ ((d>> 6)&1) ^ ((d>> 7)&1)
    nxt[20] = ((c>> 3)&1) ^ ((c>> 4)&1) ^ ((c>> 6)&1) ^ ((c>> 7)&1) ^ ((c>>28)&1) ^ ((d>> 3)&1) ^ ((d>> 4)&1) ^ ((d>> 6)&1) ^ ((d>> 7)&1)
    nxt[21] = ((c>> 2)&1) ^ ((c>> 4)&1) ^ ((c>> 5)&1) ^ ((c>> 7)&1) ^ ((c>>29)&1) ^ ((d>> 2)&1) ^ ((d>> 4)&1) ^ ((d>> 5)&1) ^ ((d>> 7)&1)
    nxt[22] = ((c>> 2)&1) ^ ((c>> 3)&1) ^ ((c>> 5)&1) ^ ((c>> 6)&1) ^ ((c>>30)&1) ^ ((d>> 2)&1) ^ ((d>> 3)&1) ^ ((d>> 5)&1) ^ ((d>> 6)&1)
    nxt[23] = ((c>> 3)&1) ^ ((c>> 4)&1) ^ ((c>> 6)&1) ^ ((c>> 7)&1) ^ ((c>>31)&1) ^ ((d>> 3)&1) ^ ((d>> 4)&1) ^ ((d>> 6)&1) ^ ((d>> 7)&1)
    nxt[24] = ((c>> 0)&1) ^ ((c>> 2)&1) ^ ((c>> 4)&1) ^ ((c>> 5)&1) ^ ((c>> 7)&1) ^ ((d>> 0)&1) ^ ((d>> 2)&1) ^ ((d>> 4)&1) ^ ((d>> 5)&1) ^ ((d>> 7)&1)
    nxt[25] = ((c>> 0)&1) ^ ((c>> 1)&1) ^ ((c>> 2)&1) ^ ((c>> 3)&1) ^ ((c>> 5)&1) ^ ((c>> 6)&1) ^ ((d>> 0)&1) ^ ((d>> 1)&1) ^ ((d>> 2)&1) ^ ((d>> 3)&1) ^ ((d>> 5)&1) ^ ((d>> 6)&1)
    nxt[26] = ((c>> 0)&1) ^ ((c>> 1)&1) ^ ((c>> 2)&1) ^ ((c>> 3)&1) ^ ((c>> 4)&1) ^ ((c>> 6)&1) ^ ((c>> 7)&1) ^ ((d>> 0)&1) ^ ((d>> 1)&1) ^ ((d>> 2)&1) ^ ((d>> 3)&1) ^ ((d>> 4)&1) ^ ((d>> 6)&1) ^ ((d>> 7)&1)
    nxt[27] = ((c>> 1)&1) ^ ((c>> 3)&1) ^ ((c>> 4)&1) ^ ((c>> 5)&1) ^ ((c>> 7)&1) ^ ((d>> 1)&1) ^ ((d>> 3)&1) ^ ((d>> 4)&1) ^ ((d>> 5)&1) ^ ((d>> 7)&1)
    nxt[28] = ((c>> 0)&1) ^ ((c>> 4)&1) ^ ((c>> 5)&1) ^ ((c>> 6)&1) ^ ((d>> 0)&1) ^ ((d>> 4)&1) ^ ((d>> 5)&1) ^ ((d>> 6)&1)
    nxt[29] = ((c>> 0)&1) ^ ((c>> 1)&1) ^ ((c>> 5)&1) ^ ((c>> 6)&1) ^ ((c>> 7)&1) ^ ((d>> 0)&1) ^ ((d>> 1)&1) ^ ((d>> 5)&1) ^ ((d>> 6)&1) ^ ((d>> 7)&1)
    nxt[30] = ((c>> 0)&1) ^ ((c>> 1)&1) ^ ((c>> 6)&1) ^ ((c>> 7)&1) ^ ((d>> 0)&1) ^ ((d>> 1)&1) ^ ((d>> 6)&1) ^ ((d>> 7)&1)
    nxt[31] = ((c>> 1)&1) ^ ((c>> 7)&1) ^ ((d>> 1)&1) ^ ((d>> 7)&1)
    result = 0
    for i in range(32):
        result |= (nxt[i] << i)
    return result


def simulate():
    frame_data = (
        [0xFF]*6 + [0x02,0x00,0x00,0x00,0x00,0x01] + [0x08,0x06] +
        [0x00,0x01,0x08,0x00,0x06,0x04,0x00,0x02] +
        [0x02,0x00,0x00,0x00,0x00,0x01] + [0xC0,0xA8,0x01,0x0A] +
        [0xFF]*6 + [0xC0,0xA8,0x01,0x0A] + [0x00]*18
    )

    # --- eth_mac_tx 레지스터 ---
    S_IDLE, S_RX, S_PRE, S_SFD, S_PAY, S_PAD, S_FCS, S_IPG = range(8)
    st = S_IDLE
    frame_buf = [0]*2048
    wr_ptr = 0; rd_ptr = 0; frame_len = 0
    cnt = 0; pad_cnt = 0; fcs_idx = 0
    fcs_reg = 0; tx_ready = 0
    rd_data = 0

    # CRC 모듈 레지스터 입력
    ci = 0; cv = 0; cd = 0  # crc_init, crc_valid, crc_data (이전 사이클 출력)
    crc_reg = 0xFFFFFFFF

    # tx_test_gen 출력 레지스터
    txd_r = 0; txv_r = 0; txs_r = 0; txe_r = 0
    tg_idx = -1  # -1=아직 미시작

    gmii_out = []

    for cyc in range(300):
        # ========== CRC 모듈: 이전 사이클 입력(ci,cv,cd)으로 계산 ==========
        crc_next = calc_crc32(crc_reg, cd)
        new_crc_reg = crc_reg
        if ci:
            new_crc_reg = 0xFFFFFFFF
        elif cv:
            new_crc_reg = crc_next

        # ========== rd_data: 이전 사이클 rd_ptr로 읽기 ==========
        new_rd_data = frame_buf[rd_ptr] if rd_ptr < 2048 else 0

        # ========== FSM ==========
        n_st = st; n_wr = wr_ptr; n_rd = rd_ptr; n_fl = frame_len
        n_cnt = cnt; n_pc = pad_cnt; n_fi = fcs_idx; n_fr = fcs_reg
        n_tr = tx_ready
        n_ci = 0; n_cv = 0; n_cd = 0
        gtxd = 0; gten = 0

        if st == S_IDLE:
            n_tr = 1; n_wr = 0; n_fl = 0
            if txv_r and txs_r:
                frame_buf[0] = txd_r
                n_wr = 1; n_st = S_RX

        elif st == S_RX:
            n_tr = 1
            if txv_r:
                frame_buf[wr_ptr] = txd_r
                n_wr = wr_ptr + 1
                if txe_r:
                    n_fl = wr_ptr + 1
                    n_tr = 0; n_rd = 0; n_cnt = 0
                    n_st = S_PRE

        elif st == S_PRE:
            gtxd = 0x55; gten = 1; n_tr = 0
            if cnt == 6:
                n_st = S_SFD
            else:
                n_cnt = cnt + 1

        elif st == S_SFD:
            gtxd = 0xD5; gten = 1; n_tr = 0
            n_ci = 1; n_rd = 1; n_pc = 0
            n_st = S_PAY

        elif st == S_PAY:
            gten = 1; gtxd = rd_data
            n_cv = 1; n_cd = rd_data
            n_pc = pad_cnt + 1
            if rd_ptr < frame_len:
                n_rd = rd_ptr + 1
            else:
                if (pad_cnt + 1) < 60:
                    n_st = S_PAD
                else:
                    n_fi = 0; n_st = S_FCS

        elif st == S_PAD:
            gtxd = 0; gten = 1
            n_cv = 1; n_cd = 0
            n_pc = pad_cnt + 1
            if (pad_cnt + 1) >= 60:
                n_fi = 0; n_st = S_FCS

        elif st == S_FCS:
            gten = 1
            if fcs_idx == 0:
                val = (~crc_next & 0xFFFFFFFF) if cv else (~crc_reg & 0xFFFFFFFF)
                n_fr = val
                gtxd = val & 0xFF
            elif fcs_idx == 1:
                gtxd = (fcs_reg >> 8) & 0xFF
            elif fcs_idx == 2:
                gtxd = (fcs_reg >> 16) & 0xFF
            elif fcs_idx == 3:
                gtxd = (fcs_reg >> 24) & 0xFF
            if fcs_idx == 3:
                n_cnt = 0; n_st = S_IPG
            else:
                n_fi = fcs_idx + 1

        elif st == S_IPG:
            gten = 0
            if cnt == 11:
                n_st = S_IDLE
            else:
                n_cnt = cnt + 1

        if gten:
            gmii_out.append(gtxd)

        # ========== tx_test_gen 모사 ==========
        n_txd = txd_r; n_txv = txv_r; n_txs = txs_r; n_txe = txe_r

        if tg_idx == -1:
            # 시작: 첫 바이트 출력
            n_txd = frame_data[0]; n_txv = 1
            n_txs = 1; n_txe = (0 == len(frame_data)-1)
            tg_idx = 0
        elif tg_idx < len(frame_data):
            if tx_ready:
                if tg_idx == len(frame_data) - 1:
                    n_txv = 0; n_txs = 0; n_txe = 0
                    tg_idx = len(frame_data)  # done
                else:
                    tg_idx += 1
                    n_txd = frame_data[tg_idx]
                    n_txs = 0
                    n_txe = (tg_idx == len(frame_data)-1)
        else:
            n_txv = 0; n_txs = 0; n_txe = 0

        # ========== 레지스터 업데이트 ==========
        st = n_st; wr_ptr = n_wr; rd_ptr = n_rd; frame_len = n_fl
        cnt = n_cnt; pad_cnt = n_pc; fcs_idx = n_fi; fcs_reg = n_fr
        tx_ready = n_tr
        ci = n_ci; cv = n_cv; cd = n_cd
        crc_reg = new_crc_reg; rd_data = new_rd_data
        txd_r = n_txd; txv_r = n_txv; txs_r = n_txs; txe_r = n_txe

        if st == S_IDLE and len(gmii_out) > 0:
            break

    # === 비교 ===
    raw = [0x55]*7 + [0xD5] + frame_data + [0x18, 0x8D, 0xEA, 0xC5]

    print(f"eth_mac_tx output: {len(gmii_out)} bytes")
    print(f"tx_raw_test expect: {len(raw)} bytes")
    print()

    mismatch = False
    for i in range(max(len(gmii_out), len(raw))):
        a = gmii_out[i] if i < len(gmii_out) else None
        b = raw[i] if i < len(raw) else None
        if a != b:
            sec = "PRE" if i < 7 else "SFD" if i == 7 else f"DATA[{i-8}]" if i < 68 else f"FCS[{i-68}]"
            aa = f"0x{a:02X}" if a is not None else "MISSING"
            bb = f"0x{b:02X}" if b is not None else "MISSING"
            print(f"  MISMATCH byte {i:3d} ({sec:10s}): eth_mac_tx={aa}, expected={bb}")
            mismatch = True

    if not mismatch:
        print("ALL BYTES MATCH")
    else:
        print()
        print("=== eth_mac_tx output ===")
        for i in range(0, len(gmii_out), 16):
            line = " ".join(f"{b:02X}" for b in gmii_out[i:i+16])
            print(f"  [{i:3d}] {line}")
        print()
        print("=== expected (tx_raw_test) ===")
        for i in range(0, len(raw), 16):
            line = " ".join(f"{b:02X}" for b in raw[i:i+16])
            print(f"  [{i:3d}] {line}")


if __name__ == "__main__":
    simulate()
