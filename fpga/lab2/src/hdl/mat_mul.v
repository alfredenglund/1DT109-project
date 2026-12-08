`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// mat_mul.v
//
// Uppsala University
// Yuan Yao <yuan.yao@it.uu.se>
// For the course 1DT109 Accelerating System with Programmable Logic Components
//
//////////////////////////////////////////////////////////////////////////////////


module mat_mul #
    (
        parameter integer DIM_LOG = 1,     /* matrix dimension in log2; e.g. A[8][8] has the DIM of 8, DIM_LOG of 3, and SIZE of 64; change this as desired;
                                              you will need to set this parameter in the testbench and the ARM software in the SDK. */
        parameter integer DIM = 2**DIM_LOG,
        parameter integer SIZE = DIM*DIM,
        parameter integer SIZE_LOG = 2*DIM_LOG,
        parameter integer DATA_WIDTH = 32
    )
    (
        // Clock and Reset shared with the AXI-Lite Slave Port
        input wire  s00_axi_aclk,
        input wire  s00_axi_aresetn,

        // AXI-Stream Slave
        output wire  s00_axis_tready,
        input  wire  [DATA_WIDTH-1 : 0] s00_axis_tdata,
        input  wire  s00_axis_tlast,
        input  wire  s00_axis_tvalid,

        // AXI-Stream Master
        output wire  m00_axis_tvalid,
        output wire  [DATA_WIDTH-1 : 0] m00_axis_tdata,
        output wire  [(DATA_WIDTH/8)-1 : 0] m00_axis_tstrb,
        output wire  m00_axis_tlast,
        input  wire  m00_axis_tready,

        // Matrix-select and Start signals coming from the AXI-Lite Slave Port
        input wire sel,
        input wire start
    );

    // control signals from AGU to the datapath
    wire en_A, en_B, en_R;
    wire rw_A, rw_B, rw_R;
    wire [SIZE_LOG-1:0] addr_A, addr_B, addr_R;
    wire clear;

    // datapath wires
    wire [DATA_WIDTH-1:0] data_out_A, data_out_B, data_out_R;
    wire [DATA_WIDTH-1:0] mac_result;

    // AXI-Stream slave input stage: sample tdata/tvalid/tlast on the falling edge.
    // The master changes these signals right at the rising edge; sampling half a
    // cycle later makes sure tdata, tvalid and tlast always belong to the same beat,
    // no matter whether the master uses blocking or non-blocking assignments.
    reg [DATA_WIDTH-1:0] s_tdata_r;
    reg s_tvalid_r;
    reg s_tlast_r;

    always @(negedge s00_axi_aclk or negedge s00_axi_aresetn) begin
        if (!s00_axi_aresetn) begin
            s_tdata_r  <= 0;
            s_tvalid_r <= 0;
            s_tlast_r  <= 0;
        end
        else begin
            s_tdata_r  <= s00_axis_tdata;
            s_tvalid_r <= s00_axis_tvalid;
            s_tlast_r  <= s00_axis_tlast;
        end
    end

    AGU #(
        .DIM_LOG(DIM_LOG), .DIM(DIM), .SIZE(SIZE),
        .SIZE_LOG(SIZE_LOG), .DATA_WIDTH(DATA_WIDTH)
    ) agu_inst (
        .s00_axi_aclk(s00_axi_aclk),
        .s00_axi_aresetn(s00_axi_aresetn),
        .s00_axis_tready(s00_axis_tready),
        .s00_axis_tlast(s_tlast_r),
        .s00_axis_tvalid(s_tvalid_r),
        .m00_axis_tvalid(m00_axis_tvalid),
        .m00_axis_tlast(m00_axis_tlast),
        .m00_axis_tready(m00_axis_tready),
        .sel(sel),
        .start(start),
        .en_A(en_A), .en_B(en_B), .en_R(en_R),
        .rw_A(rw_A), .rw_B(rw_B), .rw_R(rw_R),
        .addr_A(addr_A), .addr_B(addr_B), .addr_R(addr_R),
        .clear(clear)
    );

    // matA: written from the AXI-Stream slave, read by the MAC
    bram #(
        .DIM_LOG(DIM_LOG), .DIM(DIM), .SIZE(SIZE),
        .SIZE_LOG(SIZE_LOG), .DATA_WIDTH(DATA_WIDTH)
    ) matA (
        .s00_axi_aclk(s00_axi_aclk),
        .s00_axi_aresetn(s00_axi_aresetn),
        .en(en_A), .rw(rw_A), .addr(addr_A),
        .data_in(s_tdata_r),
        .data_out(data_out_A)
    );

    // matB: written from the AXI-Stream slave, read by the MAC
    bram #(
        .DIM_LOG(DIM_LOG), .DIM(DIM), .SIZE(SIZE),
        .SIZE_LOG(SIZE_LOG), .DATA_WIDTH(DATA_WIDTH)
    ) matB (
        .s00_axi_aclk(s00_axi_aclk),
        .s00_axi_aresetn(s00_axi_aresetn),
        .en(en_B), .rw(rw_B), .addr(addr_B),
        .data_in(s_tdata_r),
        .data_out(data_out_B)
    );

    // matR: written by the MAC, read by the AXI-Stream master
    bram #(
        .DIM_LOG(DIM_LOG), .DIM(DIM), .SIZE(SIZE),
        .SIZE_LOG(SIZE_LOG), .DATA_WIDTH(DATA_WIDTH)
    ) matR (
        .s00_axi_aclk(s00_axi_aclk),
        .s00_axi_aresetn(s00_axi_aresetn),
        .en(en_R), .rw(rw_R), .addr(addr_R),
        .data_in(mac_result),
        .data_out(data_out_R)
    );

    // MAC
    MAC #(
        .DIM_LOG(DIM_LOG), .DIM(DIM), .SIZE(SIZE),
        .SIZE_LOG(SIZE_LOG), .DATA_WIDTH(DATA_WIDTH)
    ) mac_inst (
        .s00_axi_aclk(s00_axi_aclk),
        .s00_axi_aresetn(s00_axi_aresetn),
        .clear(clear),
        .data_A(data_out_A),
        .data_B(data_out_B),
        .data_R(mac_result)
    );

    assign m00_axis_tdata = data_out_R;
    assign m00_axis_tstrb = {(DATA_WIDTH/8){1'b1}};

endmodule


//////////////////////////////////////////////////////////////////////////////////
// bram: synchronous memory, 1-cycle read latency
//////////////////////////////////////////////////////////////////////////////////
module bram #
(
    parameter integer DIM_LOG = 1,
    parameter integer DIM = 2**DIM_LOG,
    parameter integer SIZE = DIM*DIM,
    parameter integer SIZE_LOG = 2*DIM_LOG,
    parameter integer DATA_WIDTH = 32
)
(
    input wire s00_axi_aclk,
    input wire s00_axi_aresetn,
    input wire en,
    input wire rw,
    input wire [SIZE_LOG-1 : 0] addr,
    input wire [DATA_WIDTH-1 : 0] data_in,
    output reg [DATA_WIDTH-1 : 0] data_out
);
    parameter READ  = 0;
    parameter WRITE = 1;

    reg [DATA_WIDTH-1:0] mem [0:SIZE-1];

    always @(posedge s00_axi_aclk or negedge s00_axi_aresetn) begin
        if (!s00_axi_aresetn) begin
            data_out <= 0;
        end
        else if (en) begin
            if (rw == READ)
                data_out <= mem[addr];
            else
                mem[addr] <= data_in;
        end
    end
endmodule


//////////////////////////////////////////////////////////////////////////////////
// MAC: temp <= clear ? A*B : temp + A*B
// clear marks the first product of a new (row, col) element
//////////////////////////////////////////////////////////////////////////////////
module MAC #
(
    parameter integer DIM_LOG = 1,
    parameter integer DIM = 2**DIM_LOG,
    parameter integer SIZE = DIM*DIM,
    parameter integer SIZE_LOG = 2*DIM_LOG,
    parameter integer DATA_WIDTH = 32
)
(
    input wire s00_axi_aclk,
    input wire s00_axi_aresetn,
    input wire clear,
    input wire [DATA_WIDTH-1 : 0] data_A,
    input wire [DATA_WIDTH-1 : 0] data_B,
    output wire [DATA_WIDTH-1 : 0] data_R
);
    reg [DATA_WIDTH-1 : 0] temp;
    assign data_R = temp;

    always @(posedge s00_axi_aclk or negedge s00_axi_aresetn) begin
        if (!s00_axi_aresetn)
            temp <= 0;
        else if (clear)
            temp <= data_A * data_B;            // start a new accumulation
        else
            temp <= temp + data_A * data_B;     // accumulate
    end
endmodule


//////////////////////////////////////////////////////////////////////////////////
// AGU: control unit (FSM + address generation)
//////////////////////////////////////////////////////////////////////////////////
module AGU #
(
    parameter integer DIM_LOG = 1,
    parameter integer DIM = 2**DIM_LOG,
    parameter integer SIZE = DIM*DIM,
    parameter integer SIZE_LOG = 2*DIM_LOG,
    parameter integer DATA_WIDTH = 32
)
(
    input wire  s00_axi_aclk,
    input wire  s00_axi_aresetn,

    // AXI-Stream Slave
    output reg  s00_axis_tready,
    input wire  s00_axis_tlast,
    input wire  s00_axis_tvalid,

    // AXI-Stream Master
    output reg  m00_axis_tvalid,
    output reg  m00_axis_tlast,
    input wire  m00_axis_tready,

    input wire sel,
    input wire start,

    output reg en_A,
    output reg en_B,
    output reg en_R,
    output reg rw_A,
    output reg rw_B,
    output reg rw_R,
    output reg [SIZE_LOG-1 : 0] addr_A,
    output reg [SIZE_LOG-1 : 0] addr_B,
    output reg [SIZE_LOG-1 : 0] addr_R,
    output reg clear
);
    // states
    parameter S_IDLE      = 3'b000;
    parameter S_LOAD_A    = 3'b001;
    parameter S_LOAD_B    = 3'b010;
    parameter S_CALCULATE = 3'b011;
    parameter S_OUTPUT    = 3'b100;

    parameter DISABLE = 1'b0;
    parameter ENABLE  = 1'b1;
    parameter READ    = 1'b0;
    parameter WRITE   = 1'b1;

    // ---------------- internal registers ----------------
    reg [2:0] cur_state, next_state;

    // load phase: write address for matA / matB
    reg [SIZE_LOG-1 : 0] index;

    // calculate phase: loop counters (one extra bit is not needed: row can reach DIM)
    reg [SIZE_LOG-1 : 0] row;
    reg [SIZE_LOG-1 : 0] col;
    reg [SIZE_LOG-1 : 0] temp_cursor;

    // calculate phase: pipeline alignment
    // bram read takes 1 cycle, MAC takes 1 cycle
    reg first_d1;                           // temp_cursor==0, delayed 1 cycle
    reg last_d1, last_d2;                   // temp_cursor==DIM-1, delayed 1 and 2 cycles
    reg [SIZE_LOG-1 : 0] addrR_d1, addrR_d2;   // result address, delayed 1 and 2 cycles

    // output phase
    reg [SIZE_LOG-1 : 0] out_index;
    reg out_valid;

    wire flag_stop_cal;
    wire flag_stop_output;

    assign flag_stop_cal    = (row == DIM) && last_d2;
    assign flag_stop_output = (out_index == SIZE-1) && out_valid && m00_axis_tready;

    // ---------------- 1. state register ----------------
    always @(posedge s00_axi_aclk or negedge s00_axi_aresetn) begin
        if (!s00_axi_aresetn)
            cur_state <= S_IDLE;
        else
            cur_state <= next_state;
    end

    // ---------------- 2. next state logic ----------------
    always @(*) begin
        case (cur_state)
            S_IDLE:
                if (sel == 0 && s00_axis_tvalid)
                    next_state = S_LOAD_A;
                else
                    next_state = S_IDLE;

            S_LOAD_A:
                if (s00_axis_tlast && s00_axis_tready && s00_axis_tvalid)
                    next_state = S_LOAD_B;
                else
                    next_state = S_LOAD_A;

            S_LOAD_B:
                if (start)
                    next_state = S_CALCULATE;
                else
                    next_state = S_LOAD_B;

            S_CALCULATE:
                if (flag_stop_cal)
                    next_state = S_OUTPUT;
                else
                    next_state = S_CALCULATE;

            S_OUTPUT:
                if (flag_stop_output)
                    next_state = S_IDLE;
                else
                    next_state = S_OUTPUT;

            default:
                next_state = S_IDLE;
        endcase
    end

    // ---------------- load phase: index counter ----------------
    always @(posedge s00_axi_aclk or negedge s00_axi_aresetn) begin
        if (!s00_axi_aresetn) begin
            index <= 0;
        end
        else if (cur_state == S_LOAD_A || cur_state == S_LOAD_B) begin
            if (s00_axis_tvalid && s00_axis_tready) begin
                if (s00_axis_tlast)
                    index <= 0;                 // ready for the next matrix
                else
                    index <= index + 1;
            end
        end
        else begin
            index <= 0;
        end
    end

    // ---------------- calculate phase: row / col / temp_cursor ----------------
    always @(posedge s00_axi_aclk or negedge s00_axi_aresetn) begin
        if (!s00_axi_aresetn) begin
            row <= 0;
            col <= 0;
            temp_cursor <= 0;
        end
        else if (cur_state == S_CALCULATE) begin
            if (row != DIM) begin
                if (temp_cursor == DIM-1) begin
                    temp_cursor <= 0;
                    if (col == DIM-1) begin
                        col <= 0;
                        row <= row + 1;
                    end
                    else begin
                        col <= col + 1;
                    end
                end
                else begin
                    temp_cursor <= temp_cursor + 1;
                end
            end
            // row == DIM: hold, wait until the last result is written into matR
        end
        else begin
            row <= 0;
            col <= 0;
            temp_cursor <= 0;
        end
    end

    // ---------------- calculate phase: pipeline delay registers ----------------
    always @(posedge s00_axi_aclk or negedge s00_axi_aresetn) begin
        if (!s00_axi_aresetn) begin
            first_d1 <= 0;
            last_d1  <= 0;
            last_d2  <= 0;
            addrR_d1 <= 0;
            addrR_d2 <= 0;
        end
        else begin
            first_d1 <= (cur_state == S_CALCULATE) && (row != DIM) && (temp_cursor == 0);
            last_d1  <= (cur_state == S_CALCULATE) && (row != DIM) && (temp_cursor == DIM-1);
            last_d2  <= last_d1;
            addrR_d1 <= row * DIM + col;
            addrR_d2 <= addrR_d1;
        end
    end

    // ---------------- output phase: out_index / out_valid ----------------
    always @(posedge s00_axi_aclk or negedge s00_axi_aresetn) begin
        if (!s00_axi_aresetn) begin
            out_index <= 0;
            out_valid <= 0;
        end
        else if (cur_state == S_OUTPUT) begin
            if (out_valid && m00_axis_tready) begin
                out_index <= out_index + 1;     // handshake done, go to next element
                out_valid <= 0;                 // wait 1 cycle for bram read latency
            end
            else if (!out_valid) begin
                out_valid <= 1;                 // data_out of matR is now valid
            end
        end
        else begin
            out_index <= 0;
            out_valid <= 0;
        end
    end

    // ---------------- 3. output logic ----------------
    always @(*) begin
        // defaults (avoid latches)
        en_A = DISABLE;  en_B = DISABLE;  en_R = DISABLE;
        rw_A = READ;     rw_B = READ;     rw_R = READ;
        addr_A = 0;      addr_B = 0;      addr_R = 0;
        clear = 0;
        s00_axis_tready = DISABLE;
        m00_axis_tvalid = DISABLE;
        m00_axis_tlast  = DISABLE;

        case (cur_state)
            S_LOAD_A: begin
                s00_axis_tready = ENABLE;
                en_A   = s00_axis_tvalid;       // write only on handshake
                rw_A   = WRITE;
                addr_A = index;
            end

            S_LOAD_B: begin
                s00_axis_tready = ENABLE;
                en_B   = s00_axis_tvalid;       // write only on handshake
                rw_B   = WRITE;
                addr_B = index;
            end

            S_CALCULATE: begin
                // read matA[row][temp_cursor] and matB[temp_cursor][col]
                en_A   = ENABLE;
                rw_A   = READ;
                addr_A = row * DIM + temp_cursor;
                en_B   = ENABLE;
                rw_B   = READ;
                addr_B = temp_cursor * DIM + col;

                // MAC and matR, aligned with the read/MAC pipeline
                clear  = first_d1;
                en_R   = last_d2;
                rw_R   = WRITE;
                addr_R = addrR_d2;
            end

            S_OUTPUT: begin
                en_R   = ENABLE;
                rw_R   = READ;
                addr_R = out_index;
                m00_axis_tvalid = out_valid;
                m00_axis_tlast  = out_valid && (out_index == SIZE-1);
            end

            default: ;   // S_IDLE: keep defaults
        endcase
    end
endmodule
