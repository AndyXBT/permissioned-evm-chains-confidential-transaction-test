// Zeto_AnonNullifier: the token issuer (node1) is neither sender nor receiver.
const { default: PaladinClient, ZetoFactory } = require("@lfdecentralizedtrust/paladin-sdk");
const fs = require("fs");

const URLS = { node1: "http://127.0.0.1:31548", node2: "http://127.0.0.1:31648", node3: "http://127.0.0.1:31748" };
const BESU = "http://127.0.0.1:31545";
const MINT = 1000003, PAY = 424217, WAIT = 300000;
const run = Date.now().toString(36);
const out = [];
const log = (...a) => { const s = a.join(" "); console.log(s); out.push(s); };

async function rpc(url, method, params) {
  const r = await fetch(url, { method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
  const j = await r.json();
  if (j.error) return { error: j.error.message };
  return j.result;
}
const has = (obj, needle) => JSON.stringify(obj ?? null).toLowerCase().includes(needle.toLowerCase());
const amountForms = (n) => [`"${n}"`, n.toString(16).padStart(64, "0"), `"0x${n.toString(16)}"`, `"amount":${n}`];
const hasAmount = (obj, n) => amountForms(n).some((f) => has(obj, f));

async function main() {
  const c1 = new PaladinClient({ url: URLS.node1 });
  const c2 = new PaladinClient({ url: URLS.node2 });
  const [notary] = c1.getVerifiers(`issuer-${run}@node1`);
  const c3 = new PaladinClient({ url: URLS.node3 });
  const [bankA] = c2.getVerifiers(`bankA-${run}@node2`);
  const [bankB] = c3.getVerifiers(`bankB-${run}@node3`);

  log("Time (UTC):", new Date().toISOString());
  log("Roles: token issuer on node1 (neither sender nor receiver), Bank A on node2, Bank B on node3");

  const why = async (id) => JSON.stringify((await rpc(URLS.node1, "ptx_getTransactionReceipt", [id])) ?? "no receipt (timeout)");
  const dep = new ZetoFactory(c1, "zeto").newZeto(notary, { tokenName: "Zeto_AnonNullifier" });
  const token = await dep.waitForDeploy(WAIT);
  if (!token) throw new Error("deploy failed: " + (await why(await dep.id)));
  log("Token contract:", token.address);

  const m = token.mint(notary, { mints: [{ to: bankA, amount: MINT, data: "0x" }] });
  const mint = await m.waitForReceipt(WAIT);
  if (!mint?.success) throw new Error("mint failed: " + (await why(await m.id)));
  log("Mint", MINT, "to Bank A, tx:", mint.transactionHash);
  await new Promise((r) => setTimeout(r, 5000));

  const p = token.using(c2).transfer(bankA, { transfers: [{ to: bankB, amount: PAY, data: "0x" }] });
  const pay = await p.waitForReceipt(WAIT);
  if (!pay?.success) throw new Error("transfer failed: " + JSON.stringify(pay) + " id=" + (await p.id));
  log("Transfer", PAY, "Bank A -> Bank B, id:", pay.id, "tx:", pay.transactionHash);
  await new Promise((r) => setTimeout(r, 15000));

  const addr = {
    bankA: await rpc(URLS.node2, "ptx_resolveVerifier", [bankA.lookup, "domain:zeto:snark:babyjubjub", "iden3_pubkey_babyjubjub_compressed_0x"]),
    bankB: await rpc(URLS.node3, "ptx_resolveVerifier", [bankB.lookup, "domain:zeto:snark:babyjubjub", "iden3_pubkey_babyjubjub_compressed_0x"]),
  };
  log("Bank A key:", JSON.stringify(addr.bankA), "| Bank B:", JSON.stringify(addr.bankB));

  const raw = { nodes: {} };
  log("\n--- What each node can read about this transfer");
  for (const [name, url] of Object.entries(URLS)) {
    const receipt = await rpc(url, "ptx_getTransactionReceiptFull", [pay.id]);
    const domain = await rpc(url, "ptx_getDomainReceipt", ["zeto", pay.id]);
    const schemas = await rpc(url, "pstate_listSchemas", ["zeto"]);
    const states = [];
    for (const s of Array.isArray(schemas) ? schemas : []) {
      const found = await rpc(url, "pstate_queryContractStates", ["zeto", token.address, s.id, { limit: 100 }, "all"]);
      states.push({ schema: s.signature, found });
    }
    raw.nodes[name] = { receipt, domain, states };
    const count = states.reduce((n, s) => n + (Array.isArray(s.found) ? s.found.length : 0), 0);
    const errors = states.filter((s) => s.found?.error).map((s) => s.found.error);
    log(`${name}: receipt=${receipt && !receipt.error ? "yes" : "no"}, domainReceipt=${domain && !domain.error ? "yes" : "no"}, stateCount=${count}, amountReadable=${hasAmount(raw.nodes[name], PAY) ? "YES" : "no"}`);
    if (errors.length) log(`  state query error on ${name}:`, errors[0]);
  }

  log("\n--- What the Besu chain records");
  const tx = await rpc(BESU, "eth_getTransactionByHash", [pay.transactionHash]);
  const rc = await rpc(BESU, "eth_getTransactionReceipt", [pay.transactionHash]);
  raw.besu = { tx, rc };
  const chain = { input: tx?.input, logs: rc?.logs };
  log("from:", tx?.from, "| to:", tx?.to);
  log("input length (bytes):", String((tx?.input?.length - 2) / 2), "| log count:", String(rc?.logs?.length));
  log("amount found in input/logs:", hasAmount(chain, PAY) ? "YES" : "no");
  for (const k of ["bankA", "bankB"]) {
    const a = typeof addr[k] === "string" ? addr[k].slice(2) : null;
    log(`${k} key or address found in from/to/input/logs:`, a ? (has({ chain, f: tx?.from, t: tx?.to }, a) ? "YES" : "no") : "could not check");
  }

  fs.mkdirSync("out", { recursive: true });
  fs.writeFileSync("out/zeto-third-party-issuer.raw.json", JSON.stringify(raw, null, 2));
}

main()
  .catch((e) => log("FAILED:", e.message, JSON.stringify(e.response?.data ?? "")))
  .finally(() => { fs.mkdirSync("out", { recursive: true }); fs.writeFileSync("out/zeto-third-party-issuer.txt", out.join("\n") + "\n"); process.exit(0); });
