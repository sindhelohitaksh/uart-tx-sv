module uart_tx #(
 parameter CLK_HZ = 50_000_000,
 parameter BAUD = 115200,
 parameter DIV = CLK_HZ / BAUD
)(
 input wire clk, rst_n,
 input wire [7:0] tx_data,
 input wire tx_valid,
 output wire tx_ready,
 output reg tx
);

localparam [1:0] IDLE = 2'd0 , START = 2'd1 , DATA = 2'd2 , STOP = 2'd3;
reg[1:0] State , Next_State;
reg [($clog2(DIV)-1):0] baud_cnt;
reg[7:0] tx_shift;
reg[2:0] bit_cnt;
reg tx_next;

always_comb 
begin : bit_stream
Next_State = State;
case(State)

IDLE  : Next_State = tx_valid ? START : IDLE;
`ifdef BUG_1
START : Next_State = (baud_cnt==(DIV-2)) ? DATA : START;
`else
START : Next_State = (baud_cnt==(DIV-1)) ? DATA : START;
`endif
`ifdef BUG_3
DATA  : Next_State = ((baud_cnt==(DIV-1))&&(bit_cnt==3'd6)) ? STOP : DATA;
`else
DATA  : Next_State = ((baud_cnt==(DIV-1))&&(bit_cnt==3'd7)) ? STOP : DATA;
`endif
STOP  : Next_State = (baud_cnt==(DIV-1)) ? (tx_valid ? START : IDLE) : STOP;
default : Next_State = IDLE;

endcase

case(Next_State)
    IDLE  : tx_next = 1'b1;
    START : tx_next = 1'b0;
`ifdef BUG_2
    DATA  : tx_next = tx_shift[bit_cnt];
`else
    DATA  : tx_next = ((State == DATA) && (baud_cnt == (DIV-1))) ? tx_shift[bit_cnt + 1'b1] : tx_shift[bit_cnt];
`endif
    STOP  : tx_next = 1'b1;
    default : tx_next = 1'b1;
endcase

end

always @(posedge clk ) 
begin
if(!rst_n)
begin
    State    <= IDLE;
    tx       <= 1'b1;
    baud_cnt <= '0;
    bit_cnt  <= 3'd0;
    tx_shift <= 8'd0;
end
else
begin
tx <= tx_next;
if(State==DATA)
begin
    if(baud_cnt==(DIV-1))
    begin
        State <= Next_State;
        bit_cnt <= bit_cnt + 1'b1;
        baud_cnt <= '0;
    end
    else
    begin
        State <= Next_State;
        baud_cnt <= baud_cnt + 1'b1;
    end
end
else if((State==START) || (State==STOP))
begin
    bit_cnt <= 3'd0;
`ifdef BUG_1
    if((State==START && baud_cnt==(DIV-2)) || (State==STOP && baud_cnt==(DIV-1)))
`else
    if(baud_cnt==(DIV-1))
`endif
    begin
        State <= Next_State;
        baud_cnt <= '0;
`ifndef BUG_4
        if((State==STOP) && tx_valid)
        begin
            tx_shift <= tx_data;
        end
`endif
    end
    else
    begin
        State <= Next_State;
        baud_cnt <= baud_cnt + 1'b1;
    end
end
else
begin
    State <= Next_State;
    baud_cnt <= '0;
    bit_cnt <= 3'd0;
    if(tx_valid)
    begin
        tx_shift <= tx_data;
    end
end
end

end
    
`ifdef BUG_5
assign tx_ready = (State==IDLE) || (State==STOP);
`else
assign tx_ready = (State==IDLE) || ((State==STOP) && (baud_cnt==(DIV-1)));
`endif


endmodule
