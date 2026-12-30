import clsx from 'clsx';
import Link from '@docusaurus/Link';
import useDocusaurusContext from '@docusaurus/useDocusaurusContext';
import Layout from '@theme/Layout';
import HomepageFeatures from '@site/src/components/HomepageFeatures';

import Heading from '@theme/Heading';
import styles from './index.module.css';
import useBaseUrl from '@docusaurus/useBaseUrl';

function HomepageHeader() {
  const {siteConfig} = useDocusaurusContext();
  const heroLogoUrl = useBaseUrl('assets/logos/idle_logo_transparent.png');
  const demoUrl = useBaseUrl('img/idle-demo.gif');

  return (
    <header className={clsx('hero hero--primary', styles.heroBanner)}>
      <div className={clsx('container', styles.heroGrid)}>

        {/* Left: logo, title, text and button */}
        <div className={styles.heroText}>
          <div className={styles.heroTopRow}>
            <img
              className={styles.heroLogo}
              src={heroLogoUrl}
              alt="IdLE logo"
              loading="eager"
            />

            <div className={styles.heroTitleBlock}>
              <Heading as="h1" className={clsx('hero__title', styles.heroTitle)}>
                {siteConfig.title}
              </Heading>
              <p className={clsx('hero__subtitle', styles.heroSubtitle)}>
                {siteConfig.tagline}
              </p>
            </div>
          </div>

          <p className={styles.heroLead}>
            IdLE is a <b>generic, headless, configuration-driven lifecycle orchestration engine</b> for
            identity and account processes (Joiner / Mover / Leaver), built for PowerShell 7+.
          </p>

          <Link className="button button--secondary button--lg" to="/docs/use/quickstart">
            Get Started with IdLE in 5 Min ⏱️
          </Link>
        </div>

        {/* Right: demo GIF (below the text on small screens) */}
        <img
          className={styles.heroDemo}
          src={demoUrl}
          alt="Terminal demo: IdLE builds a plan from a workflow, shows its steps and executes it"
          width="1050"
          height="610"
        />

      </div>
    </header>
  );
}

export default function Home() {
  const {siteConfig} = useDocusaurusContext();
  return (
    <Layout
      title={siteConfig.tagline}
      description="IdLE is a generic, headless, configuration-driven engine for identity lifecycle automation (Joiner, Mover, Leaver), built for PowerShell 7+.">
      <HomepageHeader />
      <main>
        <HomepageFeatures />
      </main>
    </Layout>
  );
}
