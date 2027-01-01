/* Voice Buddy Website v2 — Shared Interactions (Zero external calls) */
(function () {
  'use strict';

  /* 1. Language Switcher (preserving URL hash) */
  function bindLangSwitch(el) {
    if (!el) return;
    el.addEventListener('click', function (e) {
      e.preventDefault();
      var targetLang = el.getAttribute('data-lang-target');
      var href = el.getAttribute('href') || './';
      if (href === './' && window.location.protocol === 'file:') {
        href = 'index.html';
      }
      if (targetLang) {
        try {
          localStorage.setItem('vb_lang', targetLang);
        } catch (err) {}
      }
      window.location.href = href + (window.location.hash || '');
    });
  }

  bindLangSwitch(document.getElementById('langSwitchBtn'));
  bindLangSwitch(document.getElementById('mobileLangSwitchBtn'));

  /* 2. Mobile Navigation Drawer */
  var navToggle = document.getElementById('navToggleBtn');
  var mobileMenu = document.getElementById('mobileMenu');

  function setMenuOpen(open) {
    if (!navToggle || !mobileMenu) return;
    mobileMenu.hidden = !open;
    navToggle.setAttribute('aria-expanded', open ? 'true' : 'false');
  }

  if (navToggle && mobileMenu) {
    navToggle.addEventListener('click', function () {
      var isOpen = navToggle.getAttribute('aria-expanded') === 'true';
      setMenuOpen(!isOpen);
    });

    mobileMenu.querySelectorAll('a').forEach(function (link) {
      link.addEventListener('click', function () {
        setMenuOpen(false);
      });
    });

    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && navToggle.getAttribute('aria-expanded') === 'true') {
        setMenuOpen(false);
        navToggle.focus();
      }
    });

    window.addEventListener('resize', function () {
      if (window.innerWidth >= 1024 && !mobileMenu.hidden) {
        setMenuOpen(false);
      }
    });
  }

  /* 3. Interactive Stage 1 ASR -> Stage 2 LLM Demo */
  var demoData = window.VB_DEMO_DATA;
  if (demoData && demoData.scenarios) {
    var activeScenario = demoData.defaultScenario || 'coding';
    var activeLevel = demoData.defaultLevel || 'moderate';

    var rawTitleEl = document.getElementById('rawCardTitle');
    var rawEngineEl = document.getElementById('rawEnginePill');
    var rawLatencyEl = document.getElementById('rawLatencyPill');
    var rawTextEl = document.getElementById('rawTranscriptBox');
    var rawFootEl = document.getElementById('rawCardFoot');

    var refinedCardEl = document.getElementById('refinedCard');
    var refinedTitleEl = document.getElementById('refinedCardTitle');
    var refinedEngineEl = document.getElementById('refinedEnginePill');
    var refinedTextEl = document.getElementById('polishedTextBox');
    var refinedFootEl = document.getElementById('refinedCardFoot');

    var levelBtns = document.querySelectorAll('.level-btn[data-level]');
    var scenarioBtns = document.querySelectorAll('.scenario-btn[data-scenario]');

    function renderDemo() {
      var scenario = demoData.scenarios[activeScenario];
      if (!scenario) return;
      var levelEntry = scenario.levels[activeLevel];
      if (!levelEntry) return;

      if (rawTitleEl) rawTitleEl.textContent = scenario.rawTitle;
      if (rawEngineEl) rawEngineEl.textContent = scenario.rawEngine;
      if (rawLatencyEl) rawLatencyEl.textContent = scenario.rawLatency;
      if (rawTextEl) rawTextEl.textContent = scenario.rawText;
      if (rawFootEl) rawFootEl.textContent = scenario.rawFoot;

      if (refinedTitleEl) refinedTitleEl.textContent = levelEntry.title;
      if (refinedEngineEl) refinedEngineEl.textContent = levelEntry.badge;
      if (refinedTextEl) refinedTextEl.textContent = levelEntry.text;
      if (refinedFootEl) refinedFootEl.textContent = levelEntry.foot;

      if (refinedCardEl) {
        refinedCardEl.classList.remove('is-raw', 'is-rules', 'is-llm');
        if (activeLevel === 'raw') {
          refinedCardEl.classList.add('is-raw');
        } else if (activeLevel === 'light') {
          refinedCardEl.classList.add('is-rules');
        } else {
          refinedCardEl.classList.add('is-llm');
        }
      }

      levelBtns.forEach(function (btn) {
        var selected = btn.getAttribute('data-level') === activeLevel;
        btn.classList.toggle('is-active', selected);
        btn.setAttribute('aria-selected', selected ? 'true' : 'false');
      });

      scenarioBtns.forEach(function (btn) {
        var selected = btn.getAttribute('data-scenario') === activeScenario;
        btn.classList.toggle('is-active', selected);
        btn.setAttribute('aria-pressed', selected ? 'true' : 'false');
      });
    }

    levelBtns.forEach(function (btn) {
      btn.addEventListener('click', function () {
        activeLevel = btn.getAttribute('data-level');
        renderDemo();
      });
    });

    scenarioBtns.forEach(function (btn) {
      btn.addEventListener('click', function () {
        activeScenario = btn.getAttribute('data-scenario');
        renderDemo();
      });
    });

    renderDemo();
  }

  /* 4. Terminal Copy Button */
  var copyBtn = document.getElementById('copyBuildCmdBtn');
  var cmdEl = document.getElementById('buildCmdText');
  if (copyBtn && cmdEl) {
    var defaultLabel = copyBtn.getAttribute('data-copy-label') || copyBtn.textContent;
    var copiedLabel = copyBtn.getAttribute('data-copied-label') || 'Copied!';
    var copyTimer = null;

    function showCopiedFeedback() {
      copyBtn.textContent = copiedLabel;
      copyBtn.classList.add('is-copied');
      if (copyTimer) clearTimeout(copyTimer);
      copyTimer = setTimeout(function () {
        copyBtn.textContent = defaultLabel;
        copyBtn.classList.remove('is-copied');
      }, 2000);
    }

    function fallbackCopy(text) {
      var ta = document.createElement('textarea');
      ta.value = text;
      ta.setAttribute('readonly', '');
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      var ok = false;
      try {
        ok = document.execCommand('copy');
      } catch (err) {}
      document.body.removeChild(ta);
      if (ok) showCopiedFeedback();
    }

    copyBtn.addEventListener('click', function () {
      var text = cmdEl.getAttribute('data-copy-text') || cmdEl.textContent || '';
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(showCopiedFeedback).catch(function () {
          fallbackCopy(text);
        });
      } else {
        fallbackCopy(text);
      }
    });
  }

  /* 5. Dynamic Version & Download Hydrator (same-origin latest.json) */
  fetch('downloads/latest.json', { cache: 'no-store' })
    .then(function (res) {
      if (!res.ok) throw new Error('latest.json unavailable');
      return res.json();
    })
    .then(function (data) {
      if (!data) return;
      if (data.tag) {
        document.querySelectorAll('[data-vb-version]').forEach(function (el) {
          el.textContent = data.tag;
        });
      }
      if (data.releasesUrl) {
        document.querySelectorAll('a[data-vb-release]').forEach(function (el) {
          el.href = data.releasesUrl;
        });
      }
      if (data.packages) {
        if (data.packages.dmg && data.packages.dmg.url) {
          document.querySelectorAll('a[data-vb-dmg]').forEach(function (el) {
            el.href = data.packages.dmg.url;
          });
        }
        if (data.packages.zip && data.packages.zip.url) {
          document.querySelectorAll('a[data-vb-zip]').forEach(function (el) {
            el.href = data.packages.zip.url;
          });
        }
        if (data.packages.checksums && data.packages.checksums.url) {
          document.querySelectorAll('a[data-vb-checksums]').forEach(function (el) {
            el.href = data.packages.checksums.url;
          });
        }
      }
    })
    .catch(function () {});
})();
