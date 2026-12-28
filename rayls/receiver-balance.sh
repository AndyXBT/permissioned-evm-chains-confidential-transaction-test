#!/usr/bin/env bash
# Read Bank B's balance from the token's Transfer log, after private-payment.sh.
docker exec -w /parfin/rayls-privacy-contracts rayls-pn-contracts-1 node -e '
require("dotenv").config({quiet:true});const{JsonRpcProvider,Contract,formatUnits,id,zeroPadValue}=require("ethers");
(async()=>{const p=new JsonRpcProvider(process.env.PRIVACY_NODE_B_RPC_URL),B="0x70997970C51812dc3A010C7d01b50e0d17dc79C8";
const logs=await p.getLogs({fromBlock:0,toBlock:"latest",topics:[id("Transfer(address,address,uint256)"),null,zeroPadValue(B,32)]});
for(const l of logs){const t=new Contract(l.address,["function balanceOf(address) view returns (uint256)","function symbol() view returns (string)"],p);
console.log("Bank B | token",await t.symbol(),l.address,"| tx",l.transactionHash,"| balance",formatUnits(await t.balanceOf(B),18))}
if(!logs.length)console.log("no Transfer log to the receiver");process.exit(0)})()'
