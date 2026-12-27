// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./RKit.sol";
contract MilkTest is RKit {
  uint256 constant Q=1<<96; uint256 paid_; int256 gain_;
  function fl(uint256 ph) internal returns(address c,address b){PosyLauncher.Coin memory x=coin("FLR",0.5 ether,4000,2000,0,0);x.split[3]=8000;vm.prank(ash);(c,b)=tw.launch{value:6 ether}(x,basket("FLRB",40e18,ph));}
  function bk(address b) internal pure returns(PoolKey memory){return PoolKey(address(0),b,10000,200,address(0));}
  function sq(address b) internal view returns(uint160){return uint160(uint256(PM.extsload(keccak256(abi.encode(keccak256(abi.encode(bk(b))),uint256(6))))));}
  function fpot(address c) internal view returns(uint256 p){(,,,,p,,,,)=bn.jobs(c);} function fsh(address c) internal view returns(uint256 p){(,,,,,p,,,)=bn.jobs(c);}
  function to(address b,uint160 lim) internal {PM.unlock(abi.encode(true,b,lim,int24(0),int24(0),int256(0)));} // move the basket pool to a price
  function add(address b,int24 lo,int24 hi,int256 l) internal {PM.unlock(abi.encode(false,b,uint160(0),lo,hi,l));}
  function unlockCallback(bytes calldata d) external returns(bytes memory){(bool sw,address b,uint160 lim,int24 lo,int24 hi,int256 l)=abi.decode(d,(bool,address,uint160,int24,int24,int256));int256 x;
    if(sw)x=PM.swap(bk(b),SwapParams(lim<sq(b),-1e30,lim),"");else(x,)=PM.modifyLiquidity(bk(b),ModifyParams(lo,hi,l,0),"");_o(address(0),x>>128);_o(b,int256(int128(x)));return "";}
  function _o(address c,int256 d) private {if(d>0)PM.take(c,address(this),uint256(d));else if(d<0){uint256 v=uint256(-d);if(c==address(0))PM.settle{value:v}();else{PM.sync(c);T(c).transfer(address(PM),v);PM.settle();}}}
  function buyShares(address b,address c,uint256 sh) internal {uint n=CC(b).assets().length;address[] memory A=CC(b).assets();uint256[] memory m=new uint256[](n);PoolKey[][] memory r=new PoolKey[][](n);for(uint i;i<n;i++){m[i]=100 ether;if(A[i]==W)continue;r[i]=new PoolKey[](1);r[i][0]=A[i]==c?ck(c):hp(A[i])[0];}ZAP.zapIn{value:60 ether}(ZBuy(b,sh,r,m,address(this),block.timestamp));}
  function sellShares(address b,address c) internal {uint sh=T(b).balanceOf(address(this));address[] memory A=CC(b).assets();uint n=A.length;PoolKey[][] memory r=new PoolKey[][](n);for(uint i;i<n;i++){if(A[i]==W)continue;r[i]=new PoolKey[](1);r[i][0]=A[i]==c?ck(c):hp(A[i])[0];}T(b).approve(address(ZAP),sh);ZO(address(ZAP)).zapOut(ZSell(b,sh,0,new uint256[](n),r,new uint256[](n),address(this),block.timestamp));}
  // buy dear with depth lent for a moment. pumps: how many 20-minute steps the remembered price is walked up first
  function _milk(uint pumps,uint stepMin) internal {(address c,address b)=fl(0.5 ether);churn(c,60 ether);vm.deal(address(this),1000 ether);skip(61);bn.raise(c);emit log_named_decimal_uint("floor pot",fpot(c),18);
    uint160 fair=sq(b);uint fairPx=1e36/((uint(fair)*1e9/Q)**2);uint h=address(this).balance;buyShares(b,c,170e18);
    for(uint i;i<pumps;i++){skip(stepMin*60);uint160 lim=_edge(b,-1);if(lim<sq(b))to(b,lim);bn.raise(c);to(b,fair);}
    skip(1200);uint s0=fsh(c);uint p0=fpot(c);to(b,_edge(b,1));int24 t=_tick(sq(b));int24 lo=(t/200)*200;if(t<0&&t%200!=0)lo-=200;add(b,lo-200,lo+200,int256(1400e18));
    bn.raise(c);uint got=fsh(c)-s0;uint paid=p0-fpot(c);add(b,lo-200,lo+200,-int256(1400e18));to(b,fair);sellShares(b,c);
    emit log_named_decimal_uint("fair price a share",fairPx,18);emit log_named_decimal_uint("floor paid a share",paid*1e18/got,18);emit log_named_decimal_uint("floor spent in one run",paid,18);gain_=int(address(this).balance)-int(h);paid_=paid;emit log_named_decimal_int("attacker",gain_,18);}
  function _edge(address b,int8 s) internal view returns(uint160){(uint192 seen,)=bn.eyes(keccak256(abi.encode(bk(b))));uint most=seen;for(uint i;i<20;i++)most=most*10000/9975;return uint160((uint(1)<<192)/(s>0?most*999990/1000000:most*1000100/1000000));}
  function _tick(uint160 p) internal pure returns(int24){return TickMath.getTickAtSqrtPrice(p);}
  function test_lent_depth_does_not_enlarge_the_floor_buy() public {_milk(14,20);assertLt(paid_,0.02 ether);assertLt(gain_,0);}
  function _tiny(address c,uint v) internal {vm.prank(bob);RT.swapExactIn{value:v}(SwapIn(ck(c),true,uint128(v),0,bob,block.timestamp));}
  function _raise(address c) internal returns(bool ok){skip(61);(ok,)=address(bn).call(abi.encodeCall(bn.raise,(c)));}
  function test_specks_keep_the_books_straight() public {(address c,)=fl(0.5 ether);uint n;do{assertTrue(_raise(c));n++;}while(fpot(c)>0&&n<60);for(uint i;i<40;i++){_tiny(c,40+i);assertTrue(_raise(c));assertLe(fpot(c)+pot(c),address(bn).balance);}_tiny(c,0.001 ether);assertTrue(_raise(c));assertLe(fpot(c)+pot(c),address(bn).balance);}
}
