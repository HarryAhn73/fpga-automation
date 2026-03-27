#!/usr/bin/env python3
"""eth_mac_tx 사이클 정확 시뮬레이션"""

def calc_crc32_v(c, d):
    cb = [(c >> i) & 1 for i in range(32)]
    db = [(d >> i) & 1 for i in range(8)]
    nxt = [0]*32
    nxt[0]=cb[2]^cb[8]^db[2]; nxt[1]=cb[0]^cb[3]^cb[9]^db[0]^db[3]
    nxt[2]=cb[0]^cb[1]^cb[4]^cb[10]^db[0]^db[1]^db[4]
    nxt[3]=cb[1]^cb[2]^cb[5]^cb[11]^db[1]^db[2]^db[5]
    nxt[4]=cb[0]^cb[2]^cb[3]^cb[6]^cb[12]^db[0]^db[2]^db[3]^db[6]
    nxt[5]=cb[1]^cb[3]^cb[4]^cb[7]^cb[13]^db[1]^db[3]^db[4]^db[7]
    nxt[6]=cb[4]^cb[5]^cb[14]^db[4]^db[5]
    nxt[7]=cb[0]^cb[5]^cb[6]^cb[15]^db[0]^db[5]^db[6]
    nxt[8]=cb[1]^cb[6]^cb[7]^cb[16]^db[1]^db[6]^db[7]
    nxt[9]=cb[7]^cb[17]^db[7]
    nxt[10]=cb[2]^cb[18]^db[2]; nxt[11]=cb[3]^cb[19]^db[3]
    nxt[12]=cb[0]^cb[4]^cb[20]^db[0]^db[4]
    nxt[13]=cb[0]^cb[1]^cb[5]^cb[21]^db[0]^db[1]^db[5]
    nxt[14]=cb[1]^cb[2]^cb[6]^cb[22]^db[1]^db[2]^db[6]
    nxt[15]=cb[2]^cb[3]^cb[7]^cb[23]^db[2]^db[3]^db[7]
    nxt[16]=cb[0]^cb[2]^cb[3]^cb[4]^cb[24]^db[0]^db[2]^db[3]^db[4]
    nxt[17]=cb[0]^cb[1]^cb[3]^cb[4]^cb[5]^cb[25]^db[0]^db[1]^db[3]^db[4]^db[5]
    nxt[18]=cb[0]^cb[1]^cb[2]^cb[4]^cb[5]^cb[6]^cb[26]^db[0]^db[1]^db[2]^db[4]^db[5]^db[6]
    nxt[19]=cb[1]^cb[2]^cb[3]^cb[5]^cb[6]^cb[7]^cb[27]^db[1]^db[2]^db[3]^db[5]^db[6]^db[7]
    nxt[20]=cb[3]^cb[4]^cb[6]^cb[7]^cb[28]^db[3]^db[4]^db[6]^db[7]
    nxt[21]=cb[2]^cb[4]^cb[5]^cb[7]^cb[29]^db[2]^db[4]^db[5]^db[7]
    nxt[22]=cb[2]^cb[3]^cb[5]^cb[6]^cb[30]^db[2]^db[3]^db[5]^db[6]
    nxt[23]=cb[3]^cb[4]^cb[6]^cb[7]^cb[31]^db[3]^db[4]^db[6]^db[7]
    nxt[24]=cb[0]^cb[2]^cb[4]^cb[5]^cb[7]^db[0]^db[2]^db[4]^db[5]^db[7]
    nxt[25]=cb[0]^cb[1]^cb[2]^cb[3]^cb[5]^cb[6]^db[0]^db[1]^db[2]^db[3]^db[5]^db[6]
    nxt[26]=cb[0]^cb[1]^cb[2]^cb[3]^cb[4]^cb[6]^cb[7]^db[0]^db[1]^db[2]^db[3]^db[4]^db[6]^db[7]
    nxt[27]=cb[1]^cb[3]^cb[4]^cb[5]^cb[7]^db[1]^db[3]^db[4]^db[5]^db[7]
    nxt[28]=cb[0]^cb[4]^cb[5]^cb[6]^db[0]^db[4]^db[5]^db[6]
    nxt[29]=cb[0]^cb[1]^cb[5]^cb[6]^cb[7]^db[0]^db[1]^db[5]^db[6]^db[7]
    nxt[30]=cb[0]^cb[1]^cb[6]^cb[7]^db[0]^db[1]^db[6]^db[7]
    nxt[31]=cb[1]^cb[7]^db[1]^db[7]
    return sum(nxt[i]<<i for i in range(32))

# 테스트 프레임
frame_data = bytes([
    0xFF,0xFF,0xFF,0xFF,0xFF,0xFF, 0x02,0x00,0x00,0x00,0x00,0x01,
    0x08,0x06, 0x00,0x01,0x08,0x00,0x06,0x04,0x00,0x02,
    0x02,0x00,0x00,0x00,0x00,0x01, 0xC0,0xA8,0x01,0x0A,
    0xFF,0xFF,0xFF,0xFF,0xFF,0xFF, 0xC0,0xA8,0x01,0x0A,
] + [0]*18)

expected_wire = bytes([0x55]*7 + [0xD5] + list(frame_data) + [0x18,0x8D,0xEA,0xC5])

# eth_mac_tx 상태
S_IDLE=0; S_RX=1; S_PRE=2; S_SFD=3; S_PAY=4; S_PAD=5; S_FCS=6; S_IPG=7

class MacTx:
    def __init__(self):
        self.state=S_IDLE; self.buf=[0]*2048; self.wr=0; self.rd=0; self.flen=0
        self.cnt=0; self.pad=0; self.fcs_i=0; self.fcs_r=0
        self.ci=0; self.cv=0; self.cd=0; self.cr=0xFFFFFFFF
        self.rd_data=0; self.ready=0; self.txd=0; self.tx_en=0

    def tick(self, valid, sof, eof, data):
        # BRAM read (1-cycle latency)
        n_rd_data = self.buf[self.rd] if self.rd < 2048 else 0
        # CRC combinational
        cn = calc_crc32_v(self.cr, self.cd)
        # CRC register update
        if self.ci: n_cr = 0xFFFFFFFF
        elif self.cv: n_cr = cn
        else: n_cr = self.cr

        # defaults
        n_ci=0; n_cv=0; n_cd=0
        n = dict(state=self.state, wr=self.wr, rd=self.rd, flen=self.flen,
                 cnt=self.cnt, pad=self.pad, fcs_i=self.fcs_i, fcs_r=self.fcs_r,
                 ready=self.ready, txd=self.txd, tx_en=self.tx_en)

        if self.state == S_IDLE:
            n['txd']=0; n['tx_en']=0; n['ready']=1; n['wr']=0; n['flen']=0
            if valid and sof:
                self.buf[0] = data
                n['wr']=1; n['state']=S_RX
        elif self.state == S_RX:
            n['ready']=1
            if valid:
                self.buf[self.wr] = data
                n['wr']=self.wr+1
                if eof:
                    n['flen']=self.wr+1; n['ready']=0; n['rd']=0; n['cnt']=0
                    n['state']=S_PRE
        elif self.state == S_PRE:
            n['txd']=0x55; n['tx_en']=1; n['ready']=0
            if self.cnt==6: n['state']=S_SFD
            else: n['cnt']=self.cnt+1
        elif self.state == S_SFD:
            n['txd']=0xD5; n['tx_en']=1; n['ready']=0
            n_ci=1; n['rd']=1; n['pad']=0; n['state']=S_PAY
        elif self.state == S_PAY:
            n['tx_en']=1; n['txd']=self.rd_data
            n_cv=1; n_cd=self.rd_data; n['pad']=self.pad+1
            if self.rd < self.flen:
                n['rd']=self.rd+1
            else:
                if self.pad+1 < 60: n['state']=S_PAD
                else: n['fcs_i']=0; n['state']=S_FCS
        elif self.state == S_FCS:
            n['tx_en']=1
            if self.fcs_i==0:
                if self.cv:
                    n['fcs_r']=(~cn)&0xFFFFFFFF
                else:
                    n['fcs_r']=(~self.cr)&0xFFFFFFFF
            if self.fcs_i==0:
                n['txd']=((~cn)&0xFF) if self.cv else ((~self.cr)&0xFF)
            elif self.fcs_i==1: n['txd']=(self.fcs_r>>8)&0xFF
            elif self.fcs_i==2: n['txd']=(self.fcs_r>>16)&0xFF
            elif self.fcs_i==3: n['txd']=(self.fcs_r>>24)&0xFF
            if self.fcs_i==3: n['cnt']=0; n['state']=S_IPG
            else: n['fcs_i']=self.fcs_i+1
        elif self.state == S_IPG:
            n['txd']=0; n['tx_en']=0
            if self.cnt==11: n['state']=S_IDLE
            else: n['cnt']=self.cnt+1

        # Record output BEFORE update
        out_txd = self.txd; out_en = self.tx_en

        # Update registers
        for k,v in n.items(): setattr(self, k, v)
        self.ci=n_ci; self.cv=n_cv; self.cd=n_cd; self.cr=n_cr
        self.rd_data=n_rd_data
        return out_txd, out_en

mac = MacTx()

# tx_test_gen simulation
tg_cnt = 0; tg_done = False
wire = []

for cycle in range(200):
    # tx_test_gen output
    if not tg_done and tg_cnt < 60:
        v=1; s=(tg_cnt==0); e=(tg_cnt==59); d=frame_data[tg_cnt]
    else:
        v=0; s=0; e=0; d=0

    txd, en = mac.tick(v, s, e, d)
    if en: wire.append(txd)

    # advance tx_test_gen
    if not tg_done and tg_cnt < 60 and mac.ready:
        if tg_cnt == 59: tg_done = True
        else: tg_cnt += 1

print(f"Wire bytes: {len(wire)}")
print(f"Expected:   {len(expected_wire)}")
print()

# Compare
match = True
for i in range(min(len(wire), len(expected_wire))):
    if wire[i] != expected_wire[i]:
        print(f"MISMATCH at byte {i}: got 0x{wire[i]:02X}, expected 0x{expected_wire[i]:02X}")
        match = False
        # Show context
        start = max(0, i-2)
        end = min(len(wire), i+5)
        print(f"  Got:      ...{' '.join(f'{wire[j]:02X}' for j in range(start, end))}")
        print(f"  Expected: ...{' '.join(f'{expected_wire[j]:02X}' for j in range(start, min(len(expected_wire), end)))}")
        break

if len(wire) != len(expected_wire):
    print(f"LENGTH MISMATCH: got {len(wire)}, expected {len(expected_wire)}")
    match = False

if match:
    print("PERFECT MATCH - eth_mac_tx simulation output == tx_raw_test wire format")
else:
    print()
    print("=== Full wire output ===")
    for i in range(0, len(wire), 16):
        chunk = wire[i:i+16]
        print(f"  {i:3d}: {' '.join(f'{b:02X}' for b in chunk)}")
    print()
    print("=== Expected ===")
    for i in range(0, len(expected_wire), 16):
        chunk = expected_wire[i:i+16]
        print(f"  {i:3d}: {' '.join(f'{b:02X}' for b in chunk)}")
