document.addEventListener('DOMContentLoaded', () => {
  const wordListDiv = document.getElementById('wordList');
  const selectAllChk = document.getElementById('selectAll');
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

  // --- RENDER LIBRARY ---
  function renderWords() {
    chrome.storage.local.get({ vocabList: [] }, (data) => {
      currentNotes = data.vocabList;
      wordListDiv.innerHTML = '';

      if (currentNotes.length === 0) {
        wordListDiv.innerHTML = '<div style="text-align:center; color:#888; padding: 20px; font-weight:bold;">Library is empty.</div>';
        selectAllChk.checked = false;
        return;
      }

      currentNotes.forEach((note, index) => {
        const isChecked = selectedIds.has(note.id) ? 'checked' : '';
        const card = document.createElement('div');
        card.className = 'card';
        card.innerHTML = `
          <input type="checkbox" class="chk note-chk" data-id="${note.id}" ${isChecked}>
          <div class="card-content">
            <div class="word-title">${note.word}</div>
            <input type="text" class="meaning-input" data-index="${index}" placeholder="Type meaning..." value="${note.meaning || ''}">
          </div>
          <button class="del-btn" data-id="${note.id}">✖</button>
        `;
        wordListDiv.appendChild(card);
      });

      document.querySelectorAll('.meaning-input').forEach(input => {
        input.addEventListener('input', (e) => {
          currentNotes[e.target.getAttribute('data-index')].meaning = e.target.value;
          chrome.storage.local.set({ vocabList: currentNotes });
        });
      });

      document.querySelectorAll('.note-chk').forEach(chk => {
        chk.addEventListener('change', (e) => {
          const id = e.target.getAttribute('data-id');
          if (e.target.checked) selectedIds.add(id);
          else selectedIds.delete(id);
          selectAllChk.checked = (selectedIds.size === currentNotes.length);
        });
      });

      document.querySelectorAll('.del-btn').forEach(btn => {
        btn.addEventListener('click', (e) => {
          const id = e.target.getAttribute('data-id');
          currentNotes = currentNotes.filter(n => n.id !== id);
          selectedIds.delete(id);
          chrome.storage.local.set({ vocabList: currentNotes }, renderWords);
        });
      });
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
    if(confirm("Are you sure you want to completely clear your Web Library?")) {
      selectedIds.clear();
      chrome.storage.local.set({ vocabList: [] }, renderWords);
    }
  });

  // --- MANUAL ENTRY (TAB 2) ---
  document.getElementById('addSingleBtn').addEventListener('click', () => {
    const word = document.getElementById('singleWord').value.trim();
    const meaning = document.getElementById('singleMeaning').value.trim();
    if (!word) return;

    currentNotes.unshift({
      id: Date.now().toString(),
      word: word,
      meaning: meaning,
      dateAdded: new Date().toISOString()
    });

    chrome.storage.local.set({ vocabList: currentNotes }, () => {
      document.getElementById('singleWord').value = '';
      document.getElementById('singleMeaning').value = '';
      document.querySelector('[data-target="tab-library"]').click();
      renderWords();
    });
  });

  // --- BATCH PASTE (TAB 3) ---
  document.getElementById('addBatchBtn').addEventListener('click', () => {
    const text = document.getElementById('batchInput').value.trim();
    if (!text) return;

    const lines = text.split(/\r?\n/);
    const separators = [' - ', ' : ', ' = ', ':', '-', '='];

    lines.forEach((line, index) => {
        line = line.trim();
        if (!line) return;

        let word = line;
        let meaning = '';

        for (let sep of separators) {
            if (line.includes(sep)) {
                const idx = line.indexOf(sep);
                word = line.substring(0, idx).trim();
                meaning = line.substring(idx + sep.length).trim();
                break;
            }
        }

        currentNotes.unshift({
            id: (Date.now() + index).toString(),
            word: word,
            meaning: meaning,
            dateAdded: new Date().toISOString()
        });
    });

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

  // --- HIGH-SPEED ANIMATED QR FLIPBOOK ---
  let qrInterval;
  let qrInstance = null;

  document.getElementById('qrBtn').addEventListener('click', () => {
    if (currentNotes.length === 0) return;

    const payload = JSON.stringify(currentNotes);

    // Maximize chunk size so Flutter takes fewer frames to build the string
    const chunkSize = 750;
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

    // Generate high-resolution QR codes to prevent crashing/blurring
    const renderQR = (text) => {
      if (!qrInstance) {
        qrcodeContainer.innerHTML = '';
        qrInstance = new QRCode(qrcodeContainer, {
          text: text,
          width: 512,
          height: 512,
          colorDark : "#000000",
          colorLight : "#ffffff",
          correctLevel : QRCode.CorrectLevel.L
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
      }, 400); // 400ms = High speed flashing just like Android Native!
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