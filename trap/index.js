/**
 * Minimal Drosera JS trap for Bridge Monitoring
 * - exports shouldRespond(recentBlocks)
 * - exports collect(triggering)
 *
 * Dependencies: npm i ethers
 *
 * Env:
 *  RESPONSE_CONTRACT - address of Response contract (e.g. 0x816A...)
 *  BRIDGE_ADDRESS     - address of the bridge to monitor
 *  ETHEREUM_RPC       - RPC URL (defaults to Hoodi if not set)
 *  SINGLE_TX_THRESHOLD - in ETH (default "10")
 *  AGGREGATE_THRESHOLD - in ETH (default "20")
 */

const ethers = require("ethers");

const RPC = process.env.ETHEREUM_RPC || "https://ethereum-hoodi-rpc.publicnode.com";
const provider = new ethers.JsonRpcProvider(RPC);

const BRIDGE_ADDRESS = (process.env.BRIDGE_ADDRESS || "0x0000000000000000000000000000000000000000").toLowerCase();
const SINGLE_TX_THRESHOLD = ethers.parseEther(process.env.SINGLE_TX_THRESHOLD || "10"); // 10 ETH
const AGGREGATE_THRESHOLD = ethers.parseEther(process.env.AGGREGATE_THRESHOLD || "20"); // 20 ETH

// shouldRespond: returns true if the trap should fire given recentBlocks
// recentBlocks may be an array of block numbers or objects. We handle both cases.
async function shouldRespond(recentBlocks = []) {
  try {
    let aggregateOut = 0n;

    for (const b of recentBlocks) {
      const blkNum = (typeof b === "number" || typeof b === "bigint") ? Number(b) : (b?.number ? Number(b.number) : null);
      const block = blkNum ? await provider.getBlockWithTransactions(blkNum) : (b?.transactions ? b : await provider.getBlockWithTransactions(b.number));
      if (!block || !block.transactions) continue;

      for (const tx of block.transactions) {
        if (!tx.to) continue;
        if (tx.to.toLowerCase() !== BRIDGE_ADDRESS) continue;

        const value = BigInt(tx.value.toString());
        if (value >= SINGLE_TX_THRESHOLD) {
          console.log("shouldRespond: immediate trigger, tx:", tx.hash, "value:", value.toString());
          return true;
        }
        aggregateOut += value;
      }
    }

    if (aggregateOut >= AGGREGATE_THRESHOLD) {
      console.log("shouldRespond: aggregate trigger, total:", aggregateOut.toString());
      return true;
    }

    return false;
  } catch (err) {
    console.error("shouldRespond error:", err);
    // Fail closed (don't trigger) if trap code errors
    return false;
  }
}

// collect: returns an object describing the response tx (target + calldata)
async function collect(_triggering) {
  const RESPONSE_CONTRACT = (process.env.RESPONSE_CONTRACT || "").trim();
  if (!RESPONSE_CONTRACT) throw new Error("RESPONSE_CONTRACT env var is not set");

  const iface = new ethers.Interface([ "function respond(address)" ]);
  const calldata = iface.encodeFunctionData("respond", [BRIDGE_ADDRESS]);

  // return shape: drosera consumes target + calldata; you can add value/gasLimit if needed
  return {
    target: RESPONSE_CONTRACT,
    calldata: calldata
  };
}

module.exports = {
  shouldRespond,
  collect
};
