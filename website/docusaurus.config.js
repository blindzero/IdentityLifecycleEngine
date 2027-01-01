// @ts-check
// `@type` JSDoc annotations allow editor autocompletion and type checking
// (when paired with `@ts-check`).
// There are various equivalent ways to declare your Docusaurus config.
// See: https://docusaurus.io/docs/api/docusaurus-config

const fs = require('fs');
const path = require('path');
const { themes } = require('prism-react-renderer');
const lightCodeTheme = themes.github;
const darkCodeTheme = themes.dracula;

const repoOwner = 'blindzero';
const repoName = 'IdentityLifecycleEngine';

// versions.json is created with the first documentation snapshot (tools/New-IdleDocsVersion.ps1). From then on,
// Docusaurus shows the latest snapshot under /docs and the documentation of main ("Next") under /docs/next.
const hasDocsVersions = fs.existsSync(path.join(__dirname, 'versions.json'));

// Allow importing .ps1/.psd1 files as raw source strings in MDX (for embedding examples)
function idleRawPowerShellFiles() {
  return {
    name: 'idle-raw-powershell-files',
    configureWebpack() {
      return {
        module: {
          rules: [
            {
              test: /\.(psd1|ps1)$/i,
              type: 'asset/source',
            },
          ],
        },
      };
    },
  };
}

// This runs in Node.js - Don't use client-side code here (browser APIs, JSX...)

/** @type {import('@docusaurus/types').Config} */
const config = {
  title: 'IdLE',
  tagline: 'Identity Lifecycle Engine',
  favicon: 'assets/logos/favicon.ico',

  // Future flags, see https://docusaurus.io/docs/api/docusaurus-config#future
  future: {
    v4: true, // Improve compatibility with the upcoming Docusaurus v4
  },

  // GitHub Pages serves the site under its custom domain (repository settings > Pages), so it is at the root path.
  // Without the custom domain, the base URL would have to be `/${repoName}/`.
  url: 'https://idleengine.io',
  baseUrl: '/',

  // GitHub pages deployment config.
  // If you aren't using GitHub pages, you don't need these.
  organizationName: repoOwner, // Usually your GitHub org/user name.
  projectName: repoName, // Usually your repo name.

  onBrokenLinks: 'throw',

  // Even if you don't use internationalization, you can use this field to set
  // useful metadata like html lang. For example, if your site is Chinese, you
  // may want to replace "en" with "zh-Hans".
  i18n: {
    defaultLocale: 'en',
    locales: ['en'],
  },

  presets: [
    [
      'classic',
      /** @type {import('@docusaurus/preset-classic').Options} */
      {
        docs: {
          // Use docs from repo root (/docs)
          path: '../docs',
          routeBasePath: 'docs', // docs at /docs/...
          sidebarPath: require.resolve('./sidebars.js'),
          numberPrefixParser: false, // <— keeps "01-" in ids/labels/urls

          // Docusaurus appends the path relative to /website: ../docs/... or versioned_docs/...
          editUrl: `https://github.com/${repoOwner}/${repoName}/edit/main/website/`,
          exclude: [
            '**/develop/**',
            '**/_*template.md',
            '**/index.md',
            'index.md',
            'extend/events.md',
            'extend/providers.md',
            'extend/steps.md'],
        },

        // Posts are in /website/blog, see /website/README.md
        blog: {
          path: 'blog',
          routeBasePath: 'blog', // posts at /blog/...
          blogTitle: 'IdLE Blog',
          blogDescription: 'News and background about IdLE, the Identity Lifecycle Engine',
          blogSidebarTitle: 'Recent posts',
          // Authors come from authors.yml, and the list shows only the intro of each post. Fail the build otherwise.
          onInlineAuthors: 'throw',
          onUntruncatedBlogPosts: 'throw',
        },

        theme: {
          customCss: require.resolve('./src/css/custom.css'),
        },

        sitemap: {
          changefreq: 'weekly',
          priority: 0.5,
        },
      },
    ],
  ],

  themeConfig:
    /** @type {import('@docusaurus/preset-classic').ThemeConfig} */
    ({
      // 1200 x 630 px, created from docs/assets/logos/idle_logo_flat_white_text.png
      image: 'img/idle-social-card.jpg',
      navbar: {
        title: 'IdLE',
        logo: {
          alt: 'IdLE - Identity Lifecycle Engine',
          // Transparent and without margin, created from docs/assets/logos/idle_logo_flat_white.png
          src: 'assets/logos/idle_logo_navbar.png',
        },
        items: [
          { to: '/docs/about/intro', label: 'About IdLE', position: 'left'},
          { to: '/docs/use/intro-use', label: 'Use IdLE', position: 'left'},
          { to: '/docs/extend/extensibility', label: 'Extend IdLE', position: 'left'},
          { to: '/docs/reference/intro-reference', label: 'Reference', position: 'left'},
          { to: '/blog', label: 'Blog', position: 'left'},
          ...(hasDocsVersions ? [{ type: 'docsVersionDropdown', position: 'right' }] : []),
          {
            href: `https://github.com/${repoOwner}/${repoName}`,
            label: 'GitHub',
            position: 'right',
          },
        ],
      },

      footer: {
        style: 'dark',
        links: [
          {
            title: 'Documentation',
            items: [
              { label: 'Quick Start', to: '/docs/use/quickstart' },
              { label: 'Use IdLE', to: '/docs/use/intro-use' },
              { label: 'Reference', to: '/docs/reference/intro-reference' },
            ],
          },
          {
            title: 'Project',
            items: [
              { label: 'Blog', to: '/blog' },
              { label: 'GitHub', href: `https://github.com/${repoOwner}/${repoName}` },
              { label: 'Releases', href: `https://github.com/${repoOwner}/${repoName}/releases` },
              { label: 'Issues', href: `https://github.com/${repoOwner}/${repoName}/issues` },
              { label: 'Security Policy', href: `https://github.com/${repoOwner}/${repoName}/security/policy` },
            ],
          },
        ],
        copyright: `Copyright © ${new Date().getFullYear()} IdLE Project, Built with Docusaurus.`,
      },

      prism: {
        theme: lightCodeTheme,
        darkTheme: darkCodeTheme,
        additionalLanguages: ['powershell', 'json', 'yaml', 'bash'],
      },

      // Optional: dark mode on/off (default: on, can be adjusted)
      colorMode: {
        defaultMode: 'light',
        disableSwitch: false,
        respectPrefersColorScheme: true,
      },

      zoom: {
        // for docusaurus-plugin-image-zoom
        selector: '.markdown :not(em) > img',
        background: {
          light: 'rgb(255, 255, 255)',
          dark: 'rgb(24, 25, 26)',
        },
      },
    }),

  plugins: [
    idleRawPowerShellFiles,
    // Local search (no Algolia account needed)
    [
      require.resolve('@easyops-cn/docusaurus-search-local'),
      {
        indexDocs: true,
        indexPages: true,
        indexBlog: true,
        docsRouteBasePath: '/docs',
      },
    ],

    // Redirects (helpful when docs move later)
    [
      require.resolve('@docusaurus/plugin-client-redirects'),
      {
        redirects: [
          { from: ['/docs'], to: '/docs/about/intro' },
          { from: ['/docs/reference/specs/plan-export'], to: '/docs/reference/plan-export-format' },
          { from: ['/docs/extend/intro-extend'], to: '/docs/extend/extensibility' },
          { from: ['/docs/use/walkthrough/05-providers-authentication'], to: '/docs/use/walkthrough/05-active-directory' },
        ],
      },
    ],

    // Image zoom
    require.resolve('docusaurus-plugin-image-zoom'),
  ],

  themes: [
    // GitHub-like codeblock styling (similar vibe to IOTA)
    require.resolve('@saucelabs/theme-github-codeblock'),

    // Optional Mermaid support (if installed)
    //require.resolve('@docusaurus/theme-mermaid'),
  ],

  // If you enable Mermaid theme above, also enable markdown mermaid:
  // markdown: { mermaid: true },
  markdown: {
    hooks: {
      onBrokenMarkdownLinks: 'throw',
      onBrokenMarkdownImages: 'throw',
    }
  },
};

module.exports = config;
