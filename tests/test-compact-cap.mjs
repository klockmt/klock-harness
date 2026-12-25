// Tests for opencode/plugins/compact-cap with a fake model editor.
// Run: node tests/test-compact-cap.mjs
import plugin from "../opencode/plugins/compact-cap/index.js"

let fails = 0
const check = (name, got, want) => {
  if (got === want) return console.log(`ok    ${name}`)
  console.log(`FAIL  ${name}: want ${want}, got ${got}`)
  fails++
}

// FakeModelEditor: the part of OpenCode's ModelEditor the plugin uses.
class FakeModelEditor {
  constructor(models) { this.models = models }
  list() { return this.models }
  update(providerID, id, edit) { edit(this.models.find((m) => m.providerID === providerID && m.id === id)) }
}

// compactsAt(limit): OpenCode's documented rule, with its default 15% buffer
const compactsAt = ({ context, input }) => Math.round(Math.min(input ?? context, context) * 0.85)

// capped(limit): the model's limits after the plugin ran
async function capped(limit) {
  const model = { providerID: "p", id: "m", limit: { output: 32_000, ...limit } }
  await plugin.setup({ model: { transform: async (edit) => edit(new FakeModelEditor([model])) } })
  return model.limit
}

const big = await capped({ context: 1_000_000 })
check("1M model compacts at 400k", compactsAt(big), 400_000)
check("1M model keeps its context limit", big.context, 1_000_000)
check("1M model keeps its output limit", big.output, 32_000)
check("4M model compacts at 400k", compactsAt(await capped({ context: 4_194_304 })), 400_000)
check("large input limit is lowered", compactsAt(await capped({ context: 1_048_576, input: 983_040 })), 400_000)
check("smaller input limit is kept", (await capped({ context: 1_050_000, input: 272_000 })).input, 272_000)
check("500k model compacts at 400k", compactsAt(await capped({ context: 500_000 })), 400_000)
check("432k model is untouched", (await capped({ context: 432_000 })).input, undefined)
check("256k model is untouched", (await capped({ context: 256_000 })).input, undefined)
check("model without limits is untouched", (await capped({})).input, undefined)

console.log(fails ? `${fails} test(s) failed` : "all tests passed")
process.exit(fails ? 1 : 0)
