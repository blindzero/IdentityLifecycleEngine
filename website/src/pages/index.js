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

        {/* Left: logo, title, text and buttons */}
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
            IdLE is an open-source PowerShell engine that automates joiner, mover and leaver (JML) workflows.
            You see the plan before anything changes.
          </p>

          <div className={styles.heroButtons}>
            <Link className="button button--secondary button--lg" to="/docs/use/quickstart">
              Get Started with IdLE in 5 Min ⏱️
            </Link>
            <Link className={clsx('button button--lg', styles.heroButtonOutline)} to="/docs/about/intro">
              What is IdLE?
            </Link>
          </div>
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
      description="IdLE is an open-source PowerShell engine that automates joiner, mover and leaver (JML) workflows. You see the plan before anything changes.">
      <HomepageHeader />
      <main>
        <HomepageFeatures />
      </main>
    </Layout>
  );
}
