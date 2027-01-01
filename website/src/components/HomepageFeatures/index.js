import clsx from 'clsx';
import useBaseUrl from '@docusaurus/useBaseUrl';
import Heading from '@theme/Heading';
import styles from './styles.module.css';

// The titles are eye-catchers. The texts must not contradict the core messages, see docs/develop/documentation.md.
const FeatureList = [
  {
    title: 'No more monster scripts',
    image: 'assets/img/idle_feature_joiner-mover-leaver.svg',
    alt: 'Three people with a plus, two arrows and a minus',
    description: 'Config-driven lifecycle automation: describe joiners, movers and leavers in data files that you can read and review.',
  },
  {
    title: 'Plan. Review. Run.',
    image: 'assets/img/idle_feature_plan-review-run.svg',
    alt: 'A robot arm with a checklist and a start button',
    description: 'Built for automation: run IdLE headless from a script, a CI job or a service. You see every step before it happens, and every run is traceable.',
  },
  {
    title: 'One engine. Any system.',
    image: 'assets/img/idle_feature_any-system.svg',
    alt: 'A cloud connected to servers, an extension and code',
    description: 'IdLE is system-independent: a workflow describes the steps, and providers connect your systems. Providers for common Microsoft systems are built in. Need more? Extend IdLE with your own.',
  },
];

function Feature({image, alt, title, description}) {
  return (
    <div className={clsx('col col--4')}>
      <div className="text--center">
        <img className={styles.featureImg} src={useBaseUrl(image)} alt={alt} />
      </div>
      <div className="text--center padding-horiz--md">
        <Heading as="h3">{title}</Heading>
        <p>{description}</p>
      </div>
    </div>
  );
}

export default function HomepageFeatures() {
  return (
    <section className={styles.features}>
      <div className="container">
        <div className="row">
          {FeatureList.map((props, idx) => (
            <Feature key={idx} {...props} />
          ))}
        </div>
      </div>
    </section>
  );
}
