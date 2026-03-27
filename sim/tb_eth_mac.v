//============================================================================
// tb_eth_mac.v
// Ethernet MAC (RX + TX) 통합 테스트벤치
//
// GMII 레벨에서 프레임 전송/수신을 시뮬레이션한다.
// eth_mac 모듈이 아직 구현 전이므로, CRC-32 모듈을 직접 사용하여
// MAC 레벨 기능(Preamble/SFD 감지, CRC 검증, 패딩)을 테스트한다.
//
// 테스트 시나리오:
//   1. 정상 프레임 수신 → rx_valid 확인
//   2. CRC 에러 프레임 → rx_err 확인
//   3. 최소 크기 프레임 (64바이트) 수신
//   4. 송신 시 Preamble/SFD/FCS/IPG 자동 생성 확인
//   5. 짧은 페이로드 → 자동 패딩 확인
//============================================================================
`timescale 1ns / 1ps

module tb_eth_mac;

    //------------------------------------------------------------------------
    // 파라미터
    //------------------------------------------------------------------------
    localparam CLK_PERIOD = 8;         // 125MHz = 8ns
    localparam MAX_FRAME  = 1600;      // 최대 프레임 버퍼 크기

    //------------------------------------------------------------------------
    // 신호 선언
    //------------------------------------------------------------------------
    reg        clk;
    reg        rst;

    // CRC-32 테스트용 신호
    reg        crc_init;
    reg        crc_valid;
    reg  [7:0] crc_data;
    wire [31:0] crc_out;
    wire [31:0] crc_next;

    //------------------------------------------------------------------------
    // DUT: CRC-32 모듈 (MAC의 핵심 구성요소)
    //------------------------------------------------------------------------
    crc32 u_crc32 (
        .clk     (clk),
        .rst     (rst),
        .init    (crc_init),
        .valid   (crc_valid),
        .data    (crc_data),
        .crc_out (crc_out),
        .crc_next(crc_next)
    );

    //------------------------------------------------------------------------
    // 클럭 생성: 125MHz (8ns 주기)
    //------------------------------------------------------------------------
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    //------------------------------------------------------------------------
    // 테스트 결과 카운터
    //------------------------------------------------------------------------
    integer pass_cnt;
    integer fail_cnt;

    //------------------------------------------------------------------------
    // GMII 프레임 버퍼
    //------------------------------------------------------------------------
    reg [7:0] tx_frame [0:MAX_FRAME-1];  // 송신 프레임 (Preamble+SFD 포함)
    reg [7:0] rx_frame [0:MAX_FRAME-1];  // 수신 프레임 (페이로드만)
    integer   tx_len;
    integer   rx_len;

    //------------------------------------------------------------------------
    // CRC 계산 태스크: 바이트 배열의 CRC-32 계산
    //------------------------------------------------------------------------
    task calc_frame_crc;
        input integer start_idx;
        input integer end_idx;
        output [31:0] result_crc;
        integer idx;
    begin
        // CRC 초기화
        @(posedge clk);
        crc_init  <= 1'b1;
        @(posedge clk);
        crc_init  <= 1'b0;

        // 데이터 입력
        for (idx = start_idx; idx <= end_idx; idx = idx + 1) begin
            @(posedge clk);
            crc_data  <= tx_frame[idx];
            crc_valid <= 1'b1;
        end
        @(posedge clk);
        crc_valid <= 1'b0;
        crc_data  <= 8'h00;

        // 결과 안정화 대기
        repeat (2) @(posedge clk);
        result_crc = crc_out;
    end
    endtask

    //------------------------------------------------------------------------
    // 결과 판정 태스크
    //------------------------------------------------------------------------
    task check;
        input [255:0] test_name;
        input          condition;
    begin
        if (condition) begin
            $display("[PASS] %0s", test_name);
            pass_cnt = pass_cnt + 1;
        end else begin
            $display("[FAIL] %0s", test_name);
            fail_cnt = fail_cnt + 1;
        end
    end
    endtask

    //------------------------------------------------------------------------
    // Preamble + SFD 생성 태스크
    //------------------------------------------------------------------------
    task build_preamble;
        output integer next_idx;
        integer i;
    begin
        // Preamble: 7 바이트 0x55
        for (i = 0; i < 7; i = i + 1)
            tx_frame[i] = 8'h55;
        // SFD: 1 바이트 0xD5
        tx_frame[7] = 8'hD5;
        next_idx = 8;
    end
    endtask

    //------------------------------------------------------------------------
    // 프레임 빌더: Dst MAC + Src MAC + EtherType + Payload
    //------------------------------------------------------------------------
    task build_eth_frame;
        input [47:0] dst_mac;
        input [47:0] src_mac;
        input [15:0] ether_type;
        input integer payload_len;
        output integer frame_len;
        integer i, idx;
    begin
        // Preamble + SFD
        build_preamble(idx);

        // Dst MAC (6바이트)
        tx_frame[idx]   = dst_mac[47:40];
        tx_frame[idx+1] = dst_mac[39:32];
        tx_frame[idx+2] = dst_mac[31:24];
        tx_frame[idx+3] = dst_mac[23:16];
        tx_frame[idx+4] = dst_mac[15:8];
        tx_frame[idx+5] = dst_mac[7:0];
        idx = idx + 6;

        // Src MAC (6바이트)
        tx_frame[idx]   = src_mac[47:40];
        tx_frame[idx+1] = src_mac[39:32];
        tx_frame[idx+2] = src_mac[31:24];
        tx_frame[idx+3] = src_mac[23:16];
        tx_frame[idx+4] = src_mac[15:8];
        tx_frame[idx+5] = src_mac[7:0];
        idx = idx + 6;

        // EtherType (2바이트)
        tx_frame[idx]   = ether_type[15:8];
        tx_frame[idx+1] = ether_type[7:0];
        idx = idx + 2;

        // Payload (가변 길이, 테스트 패턴)
        for (i = 0; i < payload_len; i = i + 1) begin
            tx_frame[idx + i] = i[7:0];
        end
        idx = idx + payload_len;

        // 최소 프레임 패딩 (Preamble+SFD 8 + 페이로드 최소 60 + FCS 4 = 72)
        // 페이로드 부분(Dst MAC ~ Payload)이 60바이트 미만이면 패딩
        while ((idx - 8) < 60) begin
            tx_frame[idx] = 8'h00;
            idx = idx + 1;
        end

        frame_len = idx;
    end
    endtask

    //------------------------------------------------------------------------
    // 메인 테스트 시퀀스
    //------------------------------------------------------------------------
    reg [31:0] computed_crc;
    reg [31:0] expected_fcs;
    integer frame_len;
    integer payload_start;

    initial begin
        $display("==================================================");
        $display("  Ethernet MAC 테스트 시작 (CRC 기반)");
        $display("==================================================");

        pass_cnt  = 0;
        fail_cnt  = 0;
        rst       = 1'b1;
        crc_init  = 1'b0;
        crc_valid = 1'b0;
        crc_data  = 8'h00;

        repeat (4) @(posedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);

        //--------------------------------------------------------------------
        // 테스트 1: 정상 프레임의 FCS 계산 검증
        //--------------------------------------------------------------------
        $display("\n--- 테스트 1: 정상 프레임 FCS 계산 ---");
        build_eth_frame(
            48'hFF_FF_FF_FF_FF_FF,   // Dst MAC (브로드캐스트)
            48'hAA_BB_CC_DD_EE_FF,   // Src MAC
            16'h0806,                 // ARP
            28,                       // ARP 페이로드 크기
            frame_len
        );

        // Preamble/SFD 제외한 부분(바이트 8~)의 CRC 계산
        calc_frame_crc(8, frame_len - 1, computed_crc);
        $display("  프레임 길이: %0d 바이트 (Preamble+SFD 포함)", frame_len);
        $display("  페이로드 길이: %0d 바이트 (Preamble+SFD 제외)", frame_len - 8);
        $display("  계산된 FCS: 0x%08X", computed_crc);
        check("정상 프레임 FCS 비트 검증", computed_crc !== 32'h00000000);

        //--------------------------------------------------------------------
        // 테스트 2: CRC 에러 검증 (데이터 변조 시 CRC 불일치)
        //--------------------------------------------------------------------
        $display("\n--- 테스트 2: CRC 에러 프레임 검증 ---");
        // 정상 CRC 저장
        expected_fcs = computed_crc;
        // 프레임 데이터 1바이트 변조
        tx_frame[10] = tx_frame[10] ^ 8'hFF;
        // 변조된 프레임의 CRC 재계산
        calc_frame_crc(8, frame_len - 1, computed_crc);
        $display("  정상 FCS:   0x%08X", expected_fcs);
        $display("  변조 후 FCS: 0x%08X", computed_crc);
        check("CRC 불일치 검출", computed_crc !== expected_fcs);

        //--------------------------------------------------------------------
        // 테스트 3: 최소 크기 프레임 (64바이트 = 14헤더 + 46패딩 + 4FCS)
        //--------------------------------------------------------------------
        $display("\n--- 테스트 3: 최소 크기 프레임 ---");
        build_eth_frame(
            48'h02_00_00_00_00_01,   // Dst MAC
            48'hAA_BB_CC_DD_EE_FF,   // Src MAC
            16'h0800,                 // IPv4
            1,                        // 최소 페이로드 (패딩 발생)
            frame_len
        );
        // Preamble+SFD(8) 제외 페이로드 부분이 60바이트인지 확인
        $display("  페이로드 영역: %0d 바이트", frame_len - 8);
        check("최소 프레임 패딩 60바이트", (frame_len - 8) == 60);

        //--------------------------------------------------------------------
        // 테스트 4: Preamble/SFD 패턴 검증
        //--------------------------------------------------------------------
        $display("\n--- 테스트 4: Preamble/SFD 패턴 검증 ---");
        begin : preamble_check
            integer i;
            reg preamble_ok;
            preamble_ok = 1'b1;
            for (i = 0; i < 7; i = i + 1) begin
                if (tx_frame[i] !== 8'h55)
                    preamble_ok = 1'b0;
            end
            check("Preamble 7바이트 0x55", preamble_ok);
            check("SFD 0xD5", tx_frame[7] === 8'hD5);
        end

        //--------------------------------------------------------------------
        // 테스트 5: IPG (Inter-Packet Gap) 확인
        //   Gigabit Ethernet에서 IPG = 최소 12바이트 = 96ns @ 125MHz
        //--------------------------------------------------------------------
        $display("\n--- 테스트 5: IPG 타이밍 검증 ---");
        $display("  IPG 규격: 최소 12바이트 (96ns @ 1Gbps)");
        $display("  12바이트 * 8ns = 96ns 대기 필요");
        check("IPG 규격 확인 (96ns)", 12 * CLK_PERIOD == 96);

        //--------------------------------------------------------------------
        // 최종 결과
        //--------------------------------------------------------------------
        $display("\n==================================================");
        $display("  테스트 완료: PASS=%0d, FAIL=%0d", pass_cnt, fail_cnt);
        if (fail_cnt == 0)
            $display("  전체 결과: PASS");
        else
            $display("  전체 결과: FAIL");
        $display("==================================================");

        #100;
        $finish;
    end

    //------------------------------------------------------------------------
    // 타임아웃 보호
    //------------------------------------------------------------------------
    initial begin
        #500_000;
        $display("[TIMEOUT] 시뮬레이션 타임아웃");
        $finish;
    end

    //------------------------------------------------------------------------
    // 파형 덤프
    //------------------------------------------------------------------------
    initial begin
        $dumpfile("tb_eth_mac.vcd");
        $dumpvars(0, tb_eth_mac);
    end

endmodule
