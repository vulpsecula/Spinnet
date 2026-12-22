({
  language: spinnet.environment.language,
  greeting: spinnet.localized("Hello, {name}!", {name: "Ada"}),
  once: spinnet.localized("Again {x}, {name}, {x}", {name: "{x}", x: 3}),
  fallback: spinnet.localized("Missing {name} {other}", {name: true}),
  prototype: spinnet.localized("constructor"),
  ownPrototype: spinnet.localized("__proto__"),
  inherited: spinnet.localized("{constructor} {x}", Object.create({x: "inherited"})),
  literal: spinnet.localized("Space {with space}, {}, {not-a-token}"),
  invalid: (() => {
    try { spinnet.localized(42); }
    catch (error) { return error instanceof TypeError && error.message.includes("string"); }
    return false;
  })()
})
