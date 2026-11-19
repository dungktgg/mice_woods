chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({
    id: "save-vocab",
    title: "Save '%s' to Vocab Library",
    contexts: ["selection"]
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === "save-vocab") {
    const word = info.selectionText.trim();

    chrome.storage.local.get({ vocabList: [] }, (data) => {
      const list = data.vocabList;

      // Formats exactly like the Flutter VocabNote class
      const newNote = {
        id: (Date.now() * 1000 + Math.floor(Math.random() * 1000)).toString(),
        word: word,
        meaning: "", // You can type the meaning later in the app
        dateAdded: new Date().toISOString()
      };

      list.unshift(newNote);
      chrome.storage.local.set({ vocabList: list });
    });
  }
});