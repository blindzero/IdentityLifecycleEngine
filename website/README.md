# Website

Website for IdLE, built using [Docusaurus](https://docusaurus.io/).

## Prerequisites

[Node.js](https://nodejs.org/en/download) LTS, version 22 or later (CI builds with Node.js 24).

## Local Development

This command starts a local development server and opens up a browser window. Most changes are reflected live without having to restart the server.

```powershell
cd <repo>\website
npm install
npm start
```

Cached changes (e.g. changes in docusaurus.conf.js or plugins usually require local cache removal and manual restart.

```powershell
cd <repo>\website
Remove-Item -Recurse -Force .docusaurus
npm start
```

## Synchronized Assets

The custom script `website/scripts/sync-assets.js` is used to keep assets from `docs/assets` to `website/static/assets` as Docusaurus requires statics to be served from there.

Run the script via

```powershell
cd <repo>\website
npm run sync-assets
```

## Documentation versions

See [docs/develop/documentation.md](../docs/develop/documentation.md#documentation-versions).

## Blog

The posts are in `website/blog/` and appear under `/blog`. Each post is a file `<YYYY-MM-DD>-<slug>.md`:

````markdown
---
slug: my-post
title: My post
description: One sentence for search results and link previews
authors: [blindzero]
---

The introduction, which the list of posts shows.

{/* truncate */}

The rest of the post.
````

- Authors are defined in `website/blog/authors.yml`.
- The build fails without the line `{/* truncate */}` or with an author that is not in this file.
- Link to the documentation with `/docs/...`, for example `/docs/use/quickstart`. These links show the latest release.
- With `draft: true` in the front matter, a post appears only in the local preview (`npm start`).
- Do not change the slug of a published post, because other sites link to it.

## Build

```powershell
npm run build
```

## Deployment

The website is hosted on GitHub Pages under the custom domain <https://idleengine.io>. Use this address in links to the
website. The custom domain is set in the repository settings under **Pages**, and `url` and `baseUrl` in
`docusaurus.config.js` must match it. `idle-engine.io` redirects to the main address.

| Workflow | When | What |
| --- | --- | --- |
| `.github/workflows/ci.yml` | pull requests that change `docs/`, `website/`, `tools/` or the workflow templates | docs audit and build, no deployment |
| `.github/workflows/pages.yml` | the same changes on `main` | docs audit, build and deployment to the `github-pages` environment |

Both workflows call `.github/workflows/docs-build.yml`. There is no manual deployment step: merge to `main` and wait for
the workflow **Website (Docs) - Build & Deploy**.

The build fails on broken links and images. Run the same steps locally before you open a pull request:

```powershell
pwsh -NoProfile -File ./tools/Test-DocsConsistency.ps1 -DocsPath ./docs -WebsitePath ./website
cd website
npm ci
npm run sync-assets
npm run build
```
