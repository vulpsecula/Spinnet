# Update Source

A Plugin may declare an Update Source: the GitHub repository where its newer
versions are published. A user who installed the Plugin, from a file or any
other way, can check its Library entry for a Plugin Update and apply it with
Update. General's daily check and Check Now apply accepted Plugin Updates
that ask for no more access automatically. An Update Source gives no access. Publishing needs only a
GitHub Release.

This is an addition to the current interface. It is declared in the
[manifest](manifest.md) and its shape is in the
[manifest schema](../schemas/manifest.schema.json) as `update_source`.

```json
{
  "protocol_version": "1.0",
  "engines": {"spinnet": "^1.0.0"},
  "id": "com.example.plugin",
  "name": "Example Plugin",
  "version": "1.2.0",
  "update_source": {"github": "example-org/spinnet-plugins"},
  "commands": [{"id": "example.run", "title": "Run", "execution": "javascript", "script": "run.js"}]
}
```

The [TypeScript types](../sdk/update-source.d.ts) describe this manifest data.

## Declaring it

`update_source.github` names one public repository on github.com as
`owner/repo`. The owner is 1 to 39 ASCII letters, digits and `-`, starting
with a letter or digit; the repository is 1 to 100 ASCII letters, digits, `.`,
`_` and `-`, other than `.` and `..`. No other member, host or URL is accepted.

A Plugin that declares an Update Source must also have:

- an `id` usable in a release tag: ASCII letters, digits, `.`, `_` and `-`,
  starting with a letter or digit and ending with a letter, digit, `_` or
  `-`, without `..` and not ending in `.lock`;
- a `version` that is a [SemVer 2.0.0](https://semver.org/spec/v2.0.0.html)
  version `M.m.p` with an optional `-prerelease` and no `+build` metadata.

A manifest breaking these rules is refused when it is installed.

## Publishing a version

Publish each Plugin version as its own GitHub Release in the declared
repository:

| Part | Value | Example |
| --- | --- | --- |
| Release tag | `<id>/v<version>` | `com.example.plugin/v1.2.0` |
| Release asset name | `<id>.spinnetplugin.zip` | `com.example.plugin.spinnetplugin.zip` |
| Asset contents | A ZIP holding exactly one `.spinnetplugin` folder at its top level | `Example.spinnetplugin/manifest.json`, … |

Because each tag starts with the Plugin's identity, one repository can publish
several Plugins. Zipping the package folder with Finder's Compress or
`ditto -c -k --keepParent Example.spinnetplugin com.example.plugin.spinnetplugin.zip`
produces a suitable asset. The archive may hold only plain files and folders,
stored or deflated: links, absolute or `..` paths, two paths that differ only
in case or Unicode normalization, encryption and ZIP64 are refused. A
`__MACOSX` folder is ignored.

Mark a release that should not be offered yet as a prerelease or keep it as a
draft. A published version should never change; publish a new version instead.

## Discovering a Plugin in the Library

The Library can browse public GitHub repositories. It lists published,
non-prerelease releases whose tag and asset follow the names above, grouping
versions by Plugin identity and showing the release title. The title is
supplied by the release; the package's manifest is checked when the user
chooses Install. A repository does not need a separate index file. The browser
reads up to 10 pages of 100 releases and reports when more may exist. Opening
the list installs nothing.

To show the [Plugin Icon](manifest.md) of a listed Plugin that is not
installed, and in its details the Commands and Capabilities it declares, the
Host downloads the package of its newest listed release and keeps it in its
cache, so each version is downloaded once. Nothing in it is installed or run.
The Host does this for the first 100 Plugins of a repository, for any other
when the user opens its details, and only for packages up to 2 MiB; a larger
Plugin shows its initials and no contents until it is installed.

Installing looks up the newest acceptable release for the chosen identity,
using the same package checks and per-Plugin lookup and download bounds as a
Plugin Update. An incompatible newer release can therefore be passed over for
an older compatible one. The installed package must declare the repository
being browsed as its Update Source. An identity already installed is not
replaced through discovery; its Library entry offers its normal update path.

## How a version is chosen

When the user checks a Plugin, the Host asks GitHub's public API,
unauthenticated:

1. Lists every tag in the repository that starts with `<id>/v`, however many
   releases the repository has (`GET /repos/<owner>/<repo>/git/matching-refs/tags/<id>/v`).
2. Keeps the tags whose version is strictly greater, by SemVer precedence,
   than the installed version. A tag under the prefix that is not a SemVer
   version is reported as refused.
3. Looks up the release of each of those tags from highest version to lowest
   (`GET /repos/<owner>/<repo>/releases/tags/<tag>`) and offers the first one
   it accepts. A tag without a published release, a draft and a release
   marked as a prerelease are skipped. The highest accepted version wins;
   lower ones are neither looked up nor downloaded.

A package is accepted only when all of these hold:

- it was fetched over HTTPS from the release's asset named above, at
  `https://github.com/<owner>/<repo>/releases/download/<tag>/…` for the
  declared repository and that release's own tag; the download may be
  redirected only to GitHub's download storage
  (`objects.githubusercontent.com` or `release-assets.githubusercontent.com`);
- it unpacks to one readable package;
- it has the same Plugin identity as the installed Plugin;
- it declares the same Update Source (owner and repository compare without
  regard to case);
- its `version` equals the version its tag names, so it is strictly greater
  than the installed one;
- its [Host Compatibility](compatibility.md) includes the running Host, and it
  passes every other check of an ordinary install.

A refused version is listed with its reason, and the next lower one is tried.
A version past the lookup or download bound below is listed as not tried, and
an update offered below refused versions is shown with their reasons. A failed
check, such as being offline, GitHub's rate limit or an unreadable tag list,
is reported. Either way the installed version keeps working.

The Host also checks every installed Plugin that declares an Update Source,
once a day while the user leaves automatic checks on, and when the user asks
to check all Plugins. Such a check of several Plugins lists the tags once per
repository, by the longest prefix their `<id>/v` prefixes share, and treats
each Plugin as above within the bounds below, which apply to each Plugin.
When that shared list is larger than the answer bound, each Plugin's own
prefix is listed instead. Being offline, a timeout or GitHub's rate limit
stops the check of the remaining Plugins until the next one; nothing is
retried sooner. An accepted update found by the daily check is applied unless
it asks for more access; that one, and one found when the user asked for the
check, is offered on the Plugin until the user applies it.

| Bound | Value |
| --- | --- |
| Releases looked up per check | 10 |
| Packages downloaded per check | 5 |
| Tag list or release answer size | 4 MiB |
| Package asset size | 16 MiB |
| Package asset size read for a Plugin's icon and details in the Marketplace | 2 MiB |
| Plugins of one listing whose packages are read before their details open | 100 |
| Unpacked package size | 64 MiB |
| Archive entries | 2048 |
| Download redirects | 3 |

## Applying a Plugin Update

The Host revalidates the package against the currently installed Plugin and
the install checks before replacing it. Applying a Plugin Update keeps Plugin
Storage, Plugin Settings, Menu Items and the user's agreement to its access,
and runs the version's migrations.

A version that [reaches no further](manifest.md#scopes) than the user agreed
to is applied without a confirmation sheet, automatically or when the user
chooses Update. One that asks for more is never applied on its own: it stays
offered on the Plugin, the installed version keeps working, and choosing Update
shows a sheet that lists only the added access with its purposes. Update All
shows one sheet for all of them. Settings then shows one summary alert listing
each Plugin's versions and any failure. Updates applied while Settings is closed
are summarized the next time the user opens Settings; nothing is shown on its
own. The user can turn the summary off in the alert or in the Library's options,
whose Recent Updates shows applied updates and failures with their reasons.

A Plugin without an Update Source offers no update controls. A Refused Plugin
with an Update Source can still be updated to a version this Host accepts.
Update Sources do not support downgrades, rollback, signing, authenticated
requests or sources other than GitHub Releases.

The [Update Source fixtures](../fixtures/update-source/index.json) show which
version is offered for given tags; the
[conformance matrix](../fixtures/conformance/index.json) holds accepted and
refused declarations.
