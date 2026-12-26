/* Progressive-enhancement motion choreography for LuXi (xmu-hub) site.
 * Zero external dependencies; degrades gracefully when JS is disabled or
 * prefers-reduced-motion is active. */
(() => {
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)');
  if (reduced.matches) return;

  const root = document.documentElement;
  root.classList.add('js-motion');

  /* 1. Sticky header scroll progress hairline + scrolled elevation */
  const header = document.querySelector('header');
  let progressBar = null;
  if (header) {
    progressBar = document.createElement('div');
    progressBar.className = 'scroll-progress';
    progressBar.setAttribute('aria-hidden', 'true');
    header.appendChild(progressBar);
  }

  /* 2. Scroll-triggered staggered spring reveals */
  const revealGroups = [
    '.section-heading',
    '.feature-strip',
    '.pillars-grid',
    '.mobile-copy',
    '.phone-pair',
    '.campus-grid',
    '.teaching-copy',
    '.teaching-details',
    '.trust-grid',
    '.closing',
    '.article > header',
    '.article > section',
    '.step-list',
    '.faq-list',
  ];

  const targets = [];
  const seen = new Set();

  function markReveal(el, delayMs) {
    if (!el || seen.has(el)) return;
    seen.add(el);
    el.setAttribute('data-reveal', '');
    if (delayMs > 0) {
      el.style.setProperty('--reveal-delay', `${delayMs}ms`);
    }
    targets.push(el);
  }

  for (const selector of revealGroups) {
    document.querySelectorAll(selector).forEach((node) => {
      if (
        node.classList.contains('feature-strip') ||
        node.classList.contains('pillars-grid') ||
        node.classList.contains('campus-grid') ||
        node.classList.contains('teaching-details') ||
        node.classList.contains('trust-grid') ||
        node.classList.contains('step-list') ||
        node.classList.contains('faq-list')
      ) {
        Array.from(node.children).forEach((child, index) => {
          markReveal(child, Math.min(index, 6) * 75);
        });
      } else {
        markReveal(node, 0);
      }
    });
  }

  if ('IntersectionObserver' in window && targets.length > 0) {
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) {
            entry.target.classList.add('is-revealed');
            observer.unobserve(entry.target);
          }
        }
      },
      { rootMargin: '0px 0px -8% 0px', threshold: 0.08 },
    );

    for (const el of targets) {
      const rect = el.getBoundingClientRect();
      if (rect.top < window.innerHeight * 0.92) {
        el.classList.add('is-revealed');
      } else {
        observer.observe(el);
      }
    }
  } else {
    for (const el of targets) el.classList.add('is-revealed');
  }

  /* 3. Cursor-tracking specular spotlight on elevated cards (fine pointer only) */
  const finePointer = window.matchMedia('(pointer: fine)').matches;
  if (finePointer) {
    const spotlightCards = document.querySelectorAll(
      '.rhythm-card, .pillar-card, .feature-card, .trust-card',
    );
    for (const card of spotlightCards) {
      card.addEventListener(
        'pointermove',
        (event) => {
          const rect = card.getBoundingClientRect();
          const x = ((event.clientX - rect.left) / rect.width) * 100;
          const y = ((event.clientY - rect.top) / rect.height) * 100;
          card.style.setProperty('--mx', `${x.toFixed(1)}%`);
          card.style.setProperty('--my', `${y.toFixed(1)}%`);
        },
        { passive: true },
      );
    }

    /* Subtle 3D perspective tilt on hero showcase */
    const showcase = document.querySelector('.hero-showcase');
    if (showcase) {
      let tiltRaf = 0;
      let targetRx = 0;
      let targetRy = 0;

      const applyTilt = () => {
        tiltRaf = 0;
        showcase.style.setProperty('--tilt-x', `${targetRx.toFixed(2)}deg`);
        showcase.style.setProperty('--tilt-y', `${targetRy.toFixed(2)}deg`);
      };

      showcase.addEventListener(
        'pointermove',
        (event) => {
          const rect = showcase.getBoundingClientRect();
          const nx = (event.clientX - rect.left) / rect.width - 0.5;
          const ny = (event.clientY - rect.top) / rect.height - 0.5;
          targetRy = nx * 4.2;
          targetRx = -ny * 3.4;
          if (!tiltRaf) tiltRaf = requestAnimationFrame(applyTilt);
        },
        { passive: true },
      );

      showcase.addEventListener(
        'pointerleave',
        () => {
          targetRx = 0;
          targetRy = 0;
          if (!tiltRaf) tiltRaf = requestAnimationFrame(applyTilt);
        },
        { passive: true },
      );
    }
  }

  /* 4. Smooth scroll-linked parallax for hero & mobile phone pair */
  const heroShowcase = document.querySelector('.hero-showcase');
  const heroPhone = document.querySelector('.hero-phone');
  const phonePair = document.querySelector('.phone-pair');
  const pairFrames = phonePair
    ? phonePair.querySelectorAll('.phone-frame')
    : [];

  let scrollRaf = 0;
  const updateScroll = () => {
    scrollRaf = 0;
    const scrollY = window.scrollY || window.pageYOffset;
    const maxScroll =
      document.documentElement.scrollHeight - window.innerHeight;
    const progress =
      maxScroll > 0 ? Math.min(1, Math.max(0, scrollY / maxScroll)) : 0;

    if (progressBar) {
      progressBar.style.transform = `scaleX(${progress.toFixed(4)})`;
    }
    if (header) {
      header.classList.toggle('is-scrolled', scrollY > 12);
    }

    if (heroShowcase && heroPhone) {
      const rect = heroShowcase.getBoundingClientRect();
      if (rect.bottom > -120 && rect.top < window.innerHeight + 120) {
        const centerOffset =
          (rect.top + rect.height * 0.5 - window.innerHeight * 0.5) /
          window.innerHeight;
        const phoneShift = Math.max(-22, Math.min(22, centerOffset * 34));
        heroPhone.style.setProperty('--parallax-y', `${phoneShift.toFixed(1)}px`);
      }
    }

    if (phonePair && pairFrames.length >= 2) {
      const rect = phonePair.getBoundingClientRect();
      if (rect.bottom > -100 && rect.top < window.innerHeight + 100) {
        const ratio =
          (rect.top + rect.height * 0.5 - window.innerHeight * 0.5) /
          window.innerHeight;
        const shift = Math.max(-16, Math.min(16, ratio * 22));
        pairFrames[0].style.setProperty('--pair-y', `${(-shift * 0.6).toFixed(1)}px`);
        pairFrames[1].style.setProperty('--pair-y', `${(shift * 0.85).toFixed(1)}px`);
      }
    }
  };

  const onScroll = () => {
    if (!scrollRaf) scrollRaf = requestAnimationFrame(updateScroll);
  };

  window.addEventListener('scroll', onScroll, { passive: true });
  window.addEventListener('resize', onScroll, { passive: true });
  updateScroll();
})();
