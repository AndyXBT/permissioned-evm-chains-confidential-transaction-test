// Can a payment go through when the notary (Noto) or token issuer (Zeto) node is offline?
const { default: PaladinClient, NotoFactory, ZetoFactory } = require("@lfdecentralizedtrust/paladin-sdk");
const { execSync } = require("child_process");
const fs = require("fs");
const url = (n) => `http://127.0.0.1:31${n}48`;
const run = Date.now().toString(36);
const OUT = "results/paladin/stop-node.txt";
fs.mkdirSync("results/paladin", { recursive: true }); fs.writeFileSync(OUT, "");
const log = (...a) => { const s = a.join(" "); console.log(s); fs.appendFileSync(OUT, s + "\n"); };
const sh = (c) => execSync(c, { encoding: "utf8" }).trim();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const rpc = async (u, method, params) => (await (await fetch(u, { method: "POST", headers: { "content-type": "application/json" },
  body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) })).json()).result;

function stopNode1() {
  sh("kubectl scale deploy paladin-operator -n paladin --replicas=0");
  sh("kubectl wait --for=delete pod -l app.kubernetes.io/name=paladin-operator -n paladin --timeout=120s || true");
  sh("kubectl scale sts paladin-node1 -n paladin --replicas=0");
  sh("kubectl wait --for=delete pod/paladin-node1-0 -n paladin --timeout=180s");
  log("node1 stopped. running pods:", sh("kubectl get pods -n paladin --no-headers -o custom-columns=N:.metadata.name").split("\n").join(", "));
}
async function startNode1() {
  sh("kubectl scale sts paladin-node1 -n paladin --replicas=1");
  sh("kubectl scale deploy paladin-operator -n paladin --replicas=1");
  sh("kubectl rollout status sts/paladin-node1 -n paladin --timeout=600s");
  await sleep(30000);
  log("node1 started again");
}

async function main() {
  const c1 = new PaladinClient({ url: url(5) }), c2 = new PaladinClient({ url: url(6) }), c3 = new PaladinClient({ url: url(7) });
  const [boss] = c1.getVerifiers(`boss-${run}@node1`);
  const [a] = c2.getVerifiers(`bankA-${run}@node2`);
  const [b] = c3.getVerifiers(`bankB-${run}@node3`);
  log("Time (UTC):", new Date().toISOString());
  const cases = [
    { name: "Noto (node1 is the notary)",
      make: () => new NotoFactory(c1, "noto").newNoto(boss, { name: "DEMO", symbol: "DEMO", notary: boss, notaryMode: "basic" }),
      mint: (t) => t.mint(boss, { to: a, amount: 1000003, data: "0x" }),
      send: (t, v) => t.using(c2).transfer(a, { to: b, amount: v, data: "0x" }) },
    { name: "Zeto_AnonNullifier (node1 is the issuer)",
      make: () => new ZetoFactory(c1, "zeto").newZeto(boss, { tokenName: "Zeto_AnonNullifier" }),
      mint: (t) => t.mint(boss, { mints: [{ to: a, amount: 1000003, data: "0x" }] }),
      send: (t, v) => t.using(c2).transfer(a, { transfers: [{ to: b, amount: v, data: "0x" }] }) },
  ];
  for (const k of cases) {
    log("\n== " + k.name);
    const token = await k.make().waitForDeploy(300000);
    if (!token) { log("STOPPED: deploy failed"); continue; }
    const mint = await k.mint(token).waitForReceipt(300000);
    if (!mint?.success) { log("STOPPED: mint failed"); continue; }
    await sleep(5000);
    const base = await k.send(token, 111111).waitForReceipt(300000);
    log("payment with all nodes up:", base?.success ? "succeeded" : "FAILED");
    if (!base?.success) continue;
    await sleep(10000);
    try {
      stopNode1();
      const p = k.send(token, 222222);
      const r = await p.waitForReceipt(120000);
      log("payment with node1 stopped:", r ? (r.success ? "succeeded" : "failed: " + r.failureMessage) : "no receipt after 120 s");
      const id = await p.id;
      await startNode1();
      if (!r && id) {
        let late;
        for (let i = 0; i < 36 && !late; i++) { late = await rpc(url(6), "ptx_getTransactionReceipt", [id]); if (!late) await sleep(5000); }
        log("same payment after restart:", late ? (late.success ? "succeeded" : "failed: " + late.failureMessage) : "still no receipt after 180 s");
      }
    } catch (e) {
      log("ERROR:", e.message.slice(0, 300));
      await startNode1();
    }
  }
}
main().catch((e) => log("FAILED:", e.message.slice(0, 300))).finally(() => { log("Finished (UTC):", new Date().toISOString()); process.exit(0); });
