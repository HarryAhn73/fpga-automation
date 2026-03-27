//============================================================================
// clk_gen.v
// MMCM 기반 클럭 생성 모듈
// 200MHz 차동 입력 → 125MHz + 125MHz(90도 위상) 출력
//============================================================================

`timescale 1ns / 1ps

module clk_gen (
    input  wire sys_clk_p,      // 차동 클럭 양극
    input  wire sys_clk_n,      // 차동 클럭 음극
    input  wire rst_n,          // 비동기 리셋 (Active Low)
    output wire clk_125m,       // 125MHz 출력
    output wire clk_125m_90,    // 125MHz 90도 위상 출력
    output wire clk_200m,       // 200MHz 출력 (IDELAYCTRL 기준 클럭)
    output wire locked          // MMCM 잠금 상태
);

    // 내부 신호
    wire clk_ibuf;              // IBUFDS 출력
    wire clk_mmcm_fb;          // MMCM 피드백 (BUFG 후)
    wire clk_mmcm_fb_unbuf;    // MMCM 피드백 (BUFG 전)
    wire clk_125m_unbuf;       // MMCM CLKOUT0 (버퍼 전)
    wire clk_125m_90_unbuf;    // MMCM CLKOUT1 (버퍼 전)

    //------------------------------------------------------------------------
    // 차동 클럭 입력 버퍼
    //------------------------------------------------------------------------
    IBUFDS #(
        .DIFF_TERM    ("FALSE"),
        .IBUF_LOW_PWR ("FALSE")
    ) u_ibufds (
        .O  (clk_ibuf),
        .I  (sys_clk_p),
        .IB (sys_clk_n)
    );

    //------------------------------------------------------------------------
    // MMCM 프리미티브
    // 입력: 200MHz (CLKIN1_PERIOD = 5.0ns)
    // VCO = 200MHz * 6.25 / 1 = 1250MHz
    // CLKOUT0 = 1250MHz / 10.0 = 125MHz, 위상 0도
    // CLKOUT1 = 1250MHz / 10.0 = 125MHz, 위상 90도
    //------------------------------------------------------------------------
    MMCME2_BASE #(
        .BANDWIDTH          ("OPTIMIZED"),
        .CLKFBOUT_MULT_F    (6.250),
        .CLKFBOUT_PHASE     (0.000),
        .CLKIN1_PERIOD       (5.000),       // 200MHz
        .DIVCLK_DIVIDE       (1),
        // CLKOUT0: 125MHz, 위상 0도
        .CLKOUT0_DIVIDE_F    (10.000),
        .CLKOUT0_DUTY_CYCLE  (0.500),
        .CLKOUT0_PHASE       (0.000),
        // CLKOUT1: 125MHz, 위상 90도
        .CLKOUT1_DIVIDE      (10),
        .CLKOUT1_DUTY_CYCLE  (0.500),
        .CLKOUT1_PHASE       (90.000),
        // 미사용 출력 기본값
        .CLKOUT2_DIVIDE      (1),
        .CLKOUT2_DUTY_CYCLE  (0.500),
        .CLKOUT2_PHASE       (0.000),
        .CLKOUT3_DIVIDE      (1),
        .CLKOUT3_DUTY_CYCLE  (0.500),
        .CLKOUT3_PHASE       (0.000),
        .CLKOUT4_DIVIDE      (1),
        .CLKOUT4_DUTY_CYCLE  (0.500),
        .CLKOUT4_PHASE       (0.000),
        .CLKOUT5_DIVIDE      (1),
        .CLKOUT5_DUTY_CYCLE  (0.500),
        .CLKOUT5_PHASE       (0.000),
        .CLKOUT6_DIVIDE      (1),
        .CLKOUT6_DUTY_CYCLE  (0.500),
        .CLKOUT6_PHASE       (0.000),
        .REF_JITTER1         (0.010),
        .STARTUP_WAIT        ("FALSE")
    ) u_mmcm (
        .CLKFBOUT   (clk_mmcm_fb_unbuf),
        .CLKFBOUTB  (),
        .CLKOUT0    (clk_125m_unbuf),
        .CLKOUT0B   (),
        .CLKOUT1    (clk_125m_90_unbuf),
        .CLKOUT1B   (),
        .CLKOUT2    (),
        .CLKOUT2B   (),
        .CLKOUT3    (),
        .CLKOUT3B   (),
        .CLKOUT4    (),
        .CLKOUT5    (),
        .CLKOUT6    (),
        .LOCKED     (locked),
        .CLKFBIN    (clk_mmcm_fb),
        .CLKIN1     (clk_ibuf),
        .PWRDWN     (1'b0),
        .RST        (~rst_n)              // MMCM 리셋은 Active High
    );

    //------------------------------------------------------------------------
    // 출력 클럭 버퍼 (BUFG)
    //------------------------------------------------------------------------
    BUFG u_bufg_fb (
        .O (clk_mmcm_fb),
        .I (clk_mmcm_fb_unbuf)
    );

    BUFG u_bufg_125m (
        .O (clk_125m),
        .I (clk_125m_unbuf)
    );

    BUFG u_bufg_125m_90 (
        .O (clk_125m_90),
        .I (clk_125m_90_unbuf)
    );

    // 200MHz: IBUFDS 출력을 BUFG로 버퍼링 (IDELAYCTRL 기준 클럭)
    BUFG u_bufg_200m (
        .O (clk_200m),
        .I (clk_ibuf)
    );

endmodule
