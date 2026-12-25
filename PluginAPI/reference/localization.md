# Localization

A Plugin may include a translation table in
`localizations/<BCP 47 tag>.json` in its package. Use canonical language tags
such as `zh-Hans`, `de` or `en-GB`. English is the source language in the
manifest and scripts. A tag for English without a region, including `en`,
is refused. No manifest member is needed.

Each file is a flat UTF-8 JSON object mapping complete English source strings
to translations. When loading a Plugin, the Host selects one table using
this launch's language preference from General > Language, or the macOS
language order for System. It
matches available languages using macOS localization matching, falling back
to English when none matches. Missing entries use the English source text.
Changes to the language preference take effect at the next Host launch.

The Host translates the Plugin name and description, Command titles and
descriptions, the [purposes](manifest.md#what-each-access-is-for) of its
Capabilities, and the
titles, placeholders, groups, choice titles and list column titles and
placeholders of declared configuration and settings fields. Choices without
choice titles continue to display their values. IDs, choices, keys, defaults,
inputs, External App names and Plugin Tags retain their declared values.
Translations never change a Command's identity or invalidate an existing
Action. Saved Actions show the installed Command's current title when
available.

## Scripts

`spinnet.environment.language` is the language selected for the Plugin's
text, including `en` for the English fallback. Use
`spinnet.localized(text, values)` for Plugin View text, toasts and other
script-supplied display text. It finds the translated string for the English
`text`, or uses `text` itself. A non-string `text` throws a TypeError.

The optional `values` object supplies named placeholders such as `{name}`.
The SDK substitutes each token whose name is an own property of `values`
with its JavaScript `String(value)` in one pass. Tokens without a supplied
value and other braces remain as written. Text introduced by a substitution
is left intact. Translation lookup also uses only own properties.

Write whole sentences with placeholders so translators can reorder words
and parameters. A text has one translation in the whole package, so give two
meanings two wordings ("Open" a file, "Is open"). There are no plural forms:
word a count so that it needs none, as in "Results: {count}".

For example, in `manifest.json`:

```json
{
  "protocol_version": "1.0",
  "engines": {"spinnet": "^1.0.0"},
  "id": "com.example.greeting",
  "name": "Greeting",
  "version": "1.0.0",
  "commands": [
    {"id": "greet", "title": "Say hello", "execution": "javascript",
     "is_configurable": false, "script": "greet.js"}
  ]
}
```

In `localizations/zh-Hans.json`:

```json
{
  "Greeting": "问候",
  "Say hello": "打招呼",
  "Hello, {name}!": "你好，{name}！"
}
```

In `greet.js`:

```javascript
spinnet.ui.toast(spinnet.localized("Hello, {name}!", {name: "Ada"}))
```

## Limits and refusals

The Host checks every translation table when loading a package, including
languages the user has not selected. The `localizations` directory must be
a real directory containing only regular files named with canonical BCP 47
tags and the `.json` extension. Symbolic links and subdirectories are refused;
`.DS_Store` is ignored. Limits are 32 files, 256 KiB per file, 2,000 entries
per file and 1–4,096 characters (Unicode code points) per key and value.
Keys and values must be non-blank strings. Every translation must contain
exactly the same set of tokens matching `\{[A-Za-z_][A-Za-z0-9_]*\}` as its source.
The translated manifest must still satisfy all manifest limits. A violation
refuses the Plugin and names the offending file, with the entry when applicable.

See the [translation table schema](../schemas/localization.schema.json).
The 1 MiB helper invocation limit includes the selected table.

## Testing

The [Plugin test kit](../../Sources/SpinnetPluginTestKit/README.md) loads English
by default. Select a language with
`PluginUnderTest(named: "Greeting.spinnetplugin", language: "zh-Hans")`
or the corresponding `packageAt:` initializer. The manifest and real helper
use the same selected translation table as the Host.
