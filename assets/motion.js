/* Progressive-enhancement flagship motion choreography for LuXi (xmu-hub).
 * Zero external dependencies; degrades gracefully when JS is disabled or
 * prefers-reduced-motion is active. */
(() => {
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)');
  if (reduced.matches) return;

  const root = document.documentElement;
  root.classList.add('js-motion');

  /* 1. Sticky glass header reading progress hairline + elevation */
  const header = document.querySelector('header');
  let progressBar = null;
  if (header) {
    progressBar = document.createElement('div');
    progressBar.className = 'scroll-progress';
    progressBar.setAttribute('aria-hidden', 'true');
    header.appendChild(progressBar);
  }

  /* 2. Scroll-triggered staggered spring reveals */
  const groupRevealSelectors = [
    '.feature-strip',
    '.bento-grid',
    '.desktop-showcase-grid',
    '.teaching-details',
    '.trust-grid',
    '.platform-grid',
  ];

  const singleRevealSelectors = [
    '.section-heading',
    '.phone-fan',
    '.mobile-meta-bar',
    '.teaching-copy',
    '.closing',
    '.article > section',
    '.article > .notice',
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

  for (const selector of groupRevealSelectors) {
    document.querySelectorAll(selector).forEach((container) => {
      Array.from(container.children).forEach((child, index) => {
        markReveal(child, Math.min(index, 6) * 70);
      });
    });
  }

  for (const selector of singleRevealSelectors) {
    document.querySelectorAll(selector).forEach((node) => {
      markReveal(node, 0);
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
      { rootMargin: '0px 0px -7% 0px', threshold: 0.06 },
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

  /* 3. Fine-pointer interactive polish: specular spotlight + hero 3D micro-tilt */
  const finePointer = window.matchMedia('(pointer: fine)').matches;
  const heroFloatPills = Array.from(document.querySelectorAll('.hero-float'));

  if (finePointer) {
    const spotlightCards = document.querySelectorAll(
      '.spotlight-card, .platform-card',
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

    const showcase = document.querySelector('.hero-showcase');
    if (showcase) {
      let tiltRaf = 0;
      let targetRx = 0;
      let targetRy = 0;
      let targetNx = 0;
      let targetNy = 0;

      const applyTilt = () => {
        tiltRaf = 0;
        showcase.style.setProperty('--tilt-x', `${targetRx.toFixed(2)}deg`);
        showcase.style.setProperty('--tilt-y', `${targetRy.toFixed(2)}deg`);
        for (const pill of heroFloatPills) {
          const depth = parseFloat(pill.dataset.depth || '1');
          const px = (targetNx * 14 * depth).toFixed(1);
          const py = (targetNy * 10 * depth).toFixed(1);
          pill.style.setProperty('--pill-px', `${px}px`);
          pill.style.setProperty('--pill-py', `${py}px`);
        }
      };

      showcase.addEventListener(
        'pointermove',
        (event) => {
          const rect = showcase.getBoundingClientRect();
          targetNx = (event.clientX - rect.left) / rect.width - 0.5;
          targetNy = (event.clientY - rect.top) / rect.height - 0.5;
          targetRy = targetNx * 3.8;
          targetRx = -targetNy * 3.0;
          if (!tiltRaf) tiltRaf = requestAnimationFrame(applyTilt);
        },
        { passive: true },
      );

      showcase.addEventListener(
        'pointerleave',
        () => {
          targetRx = 0;
          targetRy = 0;
          targetNx = 0;
          targetNy = 0;
          if (!tiltRaf) tiltRaf = requestAnimationFrame(applyTilt);
        },
        { passive: true },
      );
    }
  }

  /* 4. Scroll-linked parallax: hero phone, floating telemetry pills & 3-phone fan */
  const heroShowcase = document.querySelector('.hero-showcase');
  const heroPhone = document.querySelector('.hero-phone');
  const phoneFan = document.querySelector('.phone-fan');
  const fanLeft = phoneFan ? phoneFan.querySelector('.fan-left') : null;
  const fanCenter = phoneFan ? phoneFan.querySelector('.fan-center') : null;
  const fanRight = phoneFan ? phoneFan.querySelector('.fan-right') : null;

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
      header.classList.toggle('is-scrolled', scrollY > 10);
    }

    if (heroShowcase) {
      const rect = heroShowcase.getBoundingClientRect();
      if (rect.bottom > -140 && rect.top < window.innerHeight + 140) {
        const centerOffset =
          (rect.top + rect.height * 0.5 - window.innerHeight * 0.5) /
          window.innerHeight;
        if (heroPhone) {
          const phoneShift = Math.max(-24, Math.min(24, centerOffset * 36));
          heroPhone.style.setProperty(
            '--parallax-y',
            `${phoneShift.toFixed(1)}px`,
          );
        }
        for (const pill of heroFloatPills) {
          const depth = parseFloat(pill.dataset.depth || '1');
          const shift = Math.max(
            -26,
            Math.min(26, centerOffset * -28 * depth),
          );
          pill.style.setProperty('--pill-sy', `${shift.toFixed(1)}px`);
        }
      }
    }

    if (phoneFan && fanLeft && fanCenter && fanRight) {
      const rect = phoneFan.getBoundingClientRect();
      if (rect.bottom > -120 && rect.top < window.innerHeight + 120) {
        const ratio =
          (rect.top + rect.height * 0.5 - window.innerHeight * 0.5) /
          window.innerHeight;
        const clamped = Math.max(-1, Math.min(1, ratio));
        fanLeft.style.setProperty('--fan-y', `${(clamped * 24).toFixed(1)}px`);
        fanCenter.style.setProperty(
          '--fan-y',
          `${(-clamped * 16).toFixed(1)}px`,
        );
        fanRight.style.setProperty('--fan-y', `${(clamped * 24).toFixed(1)}px`);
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
