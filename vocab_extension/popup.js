document.addEventListener('DOMContentLoaded', () => {
  const wordListDiv = document.getElementById('wordList');
  const selectAllChk = document.getElementById('selectAll');
  const geminiBtn = document.getElementById('geminiBtn');
  let currentNotes = [];
  let selectedIds = new Set();

  // --- TAB SWITCHING ---
  document.querySelectorAll('.tab').forEach(tab => {
    tab.addEventListener('click', (e) => {
      document.querySelectorAll('.tab').forEach(t => t.classList.remove('active'));
      document.querySelectorAll('.content').forEach(c => c.classList.remove('active'));
      e.target.classList.add('active');
      document.getElementById(e.target.getAttribute('data-target')).classList.add('active');
    });
  });

  function updateGeminiButton() {
    const emptyCount = currentNotes.filter(n => !(n.meaning || '').trim()).length;
    geminiBtn.textContent = emptyCount > 0
      ? `Ask Gemini (${emptyCount} Empty)`
      : 'Ask Gemini (No Empty Words)';
    geminiBtn.disabled = emptyCount === 0;
    geminiBtn.style.opacity = emptyCount === 0 ? '0.5' : '1';
  }

  // --- RENDER LIBRARY ---
  function renderWords() {
    chrome.storage.local.get({ vocabList: [] }, (data) => {
      currentNotes = data.vocabList;
      wordListDiv.innerHTML = '';
      updateGeminiButton();

      if (currentNotes.length === 0) {
        const empty = document.createElement('div');
        empty.style.cssText = 'text-align:center; color:#888; padding: 20px; font-weight:bold;';
        empty.textContent = 'Library is empty.';
        wordListDiv.appendChild(empty);
        selectAllChk.checked = false;
        return;
      }

      currentNotes.forEach((note, index) => {
        const card = document.createElement('div');
        card.className = 'card';

        const chk = document.createElement('input');
        chk.type = 'checkbox';
        chk.className = 'chk note-chk';
        chk.checked = selectedIds.has(note.id);
        chk.addEventListener('change', (e) => {
          if (e.target.checked) selectedIds.add(note.id);
          else selectedIds.delete(note.id);
          selectAllChk.checked = (selectedIds.size === currentNotes.length);
        });

        const content = document.createElement('div');
        content.className = 'card-content';

        const title = document.createElement('div');
        title.className = 'word-title';
        title.textContent = note.word || '';

        const meaningInput = document.createElement('input');
        meaningInput.type = 'text';
        meaningInput.className = 'meaning-input';
        meaningInput.placeholder = 'Type meaning...';
        meaningInput.value = note.meaning || '';
        meaningInput.addEventListener('input', (e) => {
          currentNotes[index].meaning = e.target.value;
          chrome.storage.local.set({ vocabList: currentNotes });
          updateGeminiButton();
        });

        content.appendChild(title);
        content.appendChild(meaningInput);

        const delBtn = document.createElement('button');
        delBtn.className = 'del-btn';
        delBtn.textContent = '✖';
        delBtn.addEventListener('click', () => {
          currentNotes = currentNotes.filter(n => n.id !== note.id);
          selectedIds.delete(note.id);
          chrome.storage.local.set({ vocabList: currentNotes }, renderWords);
        });

        card.appendChild(chk);
        card.appendChild(content);
        card.appendChild(delBtn);
        wordListDiv.appendChild(card);
      });

      selectAllChk.checked = (selectedIds.size === currentNotes.length && currentNotes.length > 0);
    });
  }

  renderWords();

  // --- MULTI-SELECT & BULK DELETE ---
  selectAllChk.addEventListener('change', (e) => {
    if (e.target.checked) {
      currentNotes.forEach(n => selectedIds.add(n.id));
    } else {
      selectedIds.clear();
    }
    renderWords();
  });

  document.getElementById('delSelectedBtn').addEventListener('click', () => {
    if (selectedIds.size === 0) return;
    currentNotes = currentNotes.filter(n => !selectedIds.has(n.id));
    selectedIds.clear();
    chrome.storage.local.set({ vocabList: currentNotes }, renderWords);
  });

  document.getElementById('clearBtn').addEventListener('click', () => {
    if (confirm("Are you sure you want to completely clear your Web Library?")) {
      selectedIds.clear();
      chrome.storage.local.set({ vocabList: [] }, renderWords);
    }
  });

  // --- MANUAL ENTRY (TAB 2) ---
  document.getElementById('addSingleBtn').addEventListener('click', () => {
    const word = document.getElementById('singleWord').value.trim();
    const meaning = document.getElementById('singleMeaning').value.trim();
    if (!word) return;

    const normalized = word.toLowerCase();
    const existing = currentNotes.find(n => (n.word || '').trim().toLowerCase() === normalized);
    if (existing) {
      if (!(existing.meaning || '').trim() && meaning) {
        existing.meaning = meaning;
      }
    } else {
      currentNotes.unshift({
        id: `${Date.now()}_0`,
        word: word,
        meaning: meaning,
        dateAdded: new Date().toISOString()
      });
    }

    chrome.storage.local.set({ vocabList: currentNotes }, () => {
      document.getElementById('singleWord').value = '';
      document.getElementById('singleMeaning').value = '';
      document.querySelector('[data-target="tab-library"]').click();
      renderWords();
    });
  });

  // --- BATCH PASTE (TAB 3) ---
  function parseBatchLine(rawLine) {
    let line = rawLine.trim().replace(/^\d+[.)]\s+/, '').replace(/^[-*•]\s+/, '').trim();
    if (!line) return null;

    const spaced = [' — ', ' – ', ' - ', ' : ', ' = '];
    for (const sep of spaced) {
      const idx = line.indexOf(sep);
      if (idx !== -1) {
        return {
          word: line.substring(0, idx).trim(),
          meaning: line.substring(idx + sep.length).trim(),
        };
      }
    }

    const compact = line.match(/[:=]|\s+-|-\s+/);
    if (compact) {
      return {
        word: line.substring(0, compact.index).trim(),
        meaning: line.substring(compact.index + compact[0].length).trim(),
      };
    }

    return { word: line, meaning: '' };
  }

  document.getElementById('addBatchBtn').addEventListener('click', () => {
    const text = document.getElementById('batchInput').value.trim();
    if (!text) return;

    const lines = text.split(/\r?\n/);
    const baseTime = Date.now();
    const toPrepend = [];

    lines.forEach((rawLine, index) => {
      const parsed = parseBatchLine(rawLine);
      if (!parsed || !parsed.word) return;

      const normalized = parsed.word.toLowerCase();
      const existing = currentNotes.find(n => (n.word || '').trim().toLowerCase() === normalized) ||
        toPrepend.find(n => n.word.trim().toLowerCase() === normalized);

      if (existing) {
        if (!(existing.meaning || '').trim() && parsed.meaning) {
          existing.meaning = parsed.meaning;
        }
        return;
      }

      toPrepend.push({
        id: `${baseTime}_${index}`,
        word: parsed.word,
        meaning: parsed.meaning,
        dateAdded: new Date().toISOString()
      });
    });

    currentNotes.unshift(...toPrepend);

    chrome.storage.local.set({ vocabList: currentNotes }, () => {
      document.getElementById('batchInput').value = '';
      document.querySelector('[data-target="tab-library"]').click();
      renderWords();
    });
  });

  // --- COPY JSON ---
  document.getElementById('copyBtn').addEventListener('click', () => {
    if (currentNotes.length === 0) return;
    navigator.clipboard.writeText(JSON.stringify(currentNotes)).then(() => {
      const btn = document.getElementById('copyBtn');
      btn.innerText = "Copied!";
      setTimeout(() => btn.innerText = "Copy JSON", 2000);
    });
  });

  // --- ASK GEMINI FOR EMPTY MEANINGS ---
  geminiBtn.addEventListener('click', () => {
    const unknown = currentNotes
      .filter(n => !(n.meaning || '').trim())
      .map(n => n.word.trim())
      .filter(Boolean);
    if (unknown.length === 0) return;

    const prompt = [
      'Look up clear, accurate, concise meanings for these vocabulary words.',
      '',
      'STRICT OUTPUT RULES:',
      '1. Output ONLY inside a single plain text code block with no intro, no outro, and no extra explanation.',
      '2. Put one word per line in this exact format:',
      'word - concise meaning',
      '3. Always use " - " (space, hyphen, space) as the separator.',
      '4. Keep each word on the left spelled exactly as given below.',
      '5. Keep each meaning short (1 clear phrase or sentence) with NO numbering, NO bullet points, NO markdown bold (**), and NO line breaks inside a meaning.',
      '',
      'Example:',
      'ephemeral - lasting for a very short time',
      'ubiquitous - present, appearing, or found everywhere',
      '',
      'Words:',
      ...unknown
    ].join('\n');

    navigator.clipboard.writeText(prompt).catch(() => {});
    const url = `https://gemini.google.com/app?q=${encodeURIComponent(prompt)}`;
    window.open(url, '_blank');
  });

  // --- HIGH-SPEED ANIMATED QR FLIPBOOK ---
  let qrInterval;
  let qrInstance = null;

  document.getElementById('qrBtn').addEventListener('click', () => {
    if (currentNotes.length === 0) return;

    const payload = JSON.stringify(currentNotes);

    // Keep chunk size <= 600 chars so multi-byte UTF-8 payloads fit cleanly in QR codes
    const chunkSize = 600;
    const chunks = [];

    if (payload.length <= chunkSize) {
      chunks.push(payload);
    } else {
      const total = Math.ceil(payload.length / chunkSize);
      for (let i = 0; i < total; i++) {
        const start = i * chunkSize;
        const end = Math.min(start + chunkSize, payload.length);
        chunks.push(`VQR|${i + 1}|${total}|${payload.substring(start, end)}`);
      }
    }

    document.getElementById('qrOverlay').style.display = 'flex';
    let currentIndex = 0;
    const qrcodeContainer = document.getElementById('qrcode');

    const renderQR = (text) => {
      if (!qrInstance) {
        qrcodeContainer.innerHTML = '';
        qrInstance = new QRCode(qrcodeContainer, {
          text: text,
          width: 512,
          height: 512,
          colorDark: "#000000",
          colorLight: "#ffffff",
          correctLevel: QRCode.CorrectLevel.L
        });
      } else {
        qrInstance.clear();
        qrInstance.makeCode(text);
      }
    };

    renderQR(chunks[0]);

    if (chunks.length > 1) {
      document.getElementById('qrStatus').innerText = `Part 1 of ${chunks.length}`;
      qrInterval = setInterval(() => {
        currentIndex = (currentIndex + 1) % chunks.length;
        renderQR(chunks[currentIndex]);
        document.getElementById('qrStatus').innerText = `Part ${currentIndex + 1} of ${chunks.length}`;
      }, 400);
    } else {
      document.getElementById('qrStatus').innerText = "Ready to scan!";
    }
  });

  // Close QR Overlay
  document.getElementById('closeQrBtn').addEventListener('click', () => {
    clearInterval(qrInterval);
    document.getElementById('qrOverlay').style.display = 'none';
    if (qrInstance) {
      qrInstance.clear();
      qrInstance = null;
    }
  });
});
