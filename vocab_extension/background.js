chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({
    id: "save-vocab",
    title: "Save '%s' to Vocab Library",
    contexts: ["selection"]
  });
});

chrome.contextMenus.onClicked.addListener((info) => {
  if (info.menuItemId === "save-vocab") {
    const word = (info.selectionText || "").trim();
    if (!word) return;

    chrome.storage.local.get({ vocabList: [] }, (data) => {
      const list = data.vocabList;
      const normalized = word.toLowerCase();
      if (list.some((n) => (n.word || "").trim().toLowerCase() === normalized)) {
        return; // Reject duplicate word
      }

      const newNote = {
        id: (Date.now() * 1000 + Math.floor(Math.random() * 1000)).toString(),
        word: word,
        meaning: "",
        dateAdded: new Date().toISOString()
      };

      list.unshift(newNote);
      chrome.storage.local.set({ vocabList: list });
    });
  }
});
