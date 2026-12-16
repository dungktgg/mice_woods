// Automatically populates Gemini's input box when opened with ?q=...
(function () {
  const params = new URLSearchParams(window.location.search);
  const prompt = params.get('q');
  if (!prompt || !prompt.trim()) return;

  function findEditor() {
    return (
      document.querySelector('rich-textarea div.ql-editor[contenteditable="true"]') ||
      document.querySelector('div.ql-editor[contenteditable="true"]') ||
      document.querySelector('div[contenteditable="true"][role="textbox"]') ||
      document.querySelector('textarea')
    );
  }

  function injectPrompt(editor, text) {
    editor.focus();
    if (editor.tagName === 'TEXTAREA' || editor.tagName === 'INPUT') {
      editor.value = text;
    } else {
      editor.textContent = '';
      const lines = text.split('\n');
      lines.forEach((line) => {
        const p = document.createElement('p');
        p.textContent = line;
        editor.appendChild(p);
      });
    }
    editor.dispatchEvent(new Event('input', { bubbles: true }));
    editor.dispatchEvent(new Event('change', { bubbles: true }));

    // Clean URL so refreshing doesn't re-inject
    const cleanUrl = window.location.origin + window.location.pathname;
    window.history.replaceState({}, '', cleanUrl);
  }

  let attempts = 0;
  const maxAttempts = 40; // ~10s max wait for SPA hydration
  const poll = setInterval(() => {
    attempts++;
    const editor = findEditor();
    if (editor) {
      clearInterval(poll);
      injectPrompt(editor, prompt);
    } else if (attempts >= maxAttempts) {
      clearInterval(poll);
    }
  }, 250);
})();
