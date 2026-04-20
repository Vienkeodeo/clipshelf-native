const STORAGE_KEY = "clipshelf_entries_v1";

const state = {
  entries: loadEntries(),
  query: "",
  filter: "all",
};

const elements = {
  entries: document.querySelector("#entries"),
  emptyState: document.querySelector("#empty-state"),
  searchInput: document.querySelector("#search-input"),
  filterSelect: document.querySelector("#filter-select"),
  manualTitle: document.querySelector("#manual-title"),
  manualText: document.querySelector("#manual-text"),
  dropzone: document.querySelector("#dropzone"),
  entryTemplate: document.querySelector("#entry-template"),
  statTotal: document.querySelector("#stat-total"),
  statText: document.querySelector("#stat-text"),
  statImage: document.querySelector("#stat-image"),
  statScreenshot: document.querySelector("#stat-screenshot"),
};

document.querySelector("#save-text-btn").addEventListener("click", saveTextFromClipboard);
document.querySelector("#save-image-btn").addEventListener("click", saveImageFromClipboard);
document.querySelector("#capture-screen-btn").addEventListener("click", captureScreen);
document.querySelector("#save-manual-btn").addEventListener("click", saveManualEntry);
document.querySelector("#clear-all-btn").addEventListener("click", clearAllEntries);
elements.searchInput.addEventListener("input", (event) => {
  state.query = event.target.value.trim().toLowerCase();
  render();
});
elements.filterSelect.addEventListener("change", (event) => {
  state.filter = event.target.value;
  render();
});

elements.entries.addEventListener("click", handleEntryActions);
bindDropzone();
bindPasteShortcut();
render();

function loadEntries() {
  try {
    return JSON.parse(localStorage.getItem(STORAGE_KEY) || "[]");
  } catch {
    return [];
  }
}

function persist() {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(state.entries));
}

function createEntry({ type, title, text = "", image = "" }) {
  return {
    id: crypto.randomUUID(),
    type,
    title,
    text,
    image,
    createdAt: new Date().toISOString(),
  };
}

function addEntry(entry) {
  state.entries.unshift(entry);
  persist();
  render();
}

async function saveTextFromClipboard() {
  try {
    const text = await navigator.clipboard.readText();
    if (!text.trim()) {
      alert("Clipboard hiện không có text.");
      return;
    }

    addEntry(
      createEntry({
        type: "text",
        title: buildTitleFromText(text),
        text,
      }),
    );
  } catch (error) {
    console.error(error);
    alert("Chrome đang chặn đọc clipboard text. Hãy cho phép quyền truy cập clipboard.");
  }
}

async function saveImageFromClipboard() {
  try {
    const imageDataUrl = await readImageFromClipboard();
    addEntry(
      createEntry({
        type: "image",
        title: `Ảnh clipboard ${formatTime(new Date().toISOString())}`,
        image: imageDataUrl,
      }),
    );
  } catch (error) {
    console.error(error);
    alert(error.message || "Không đọc được ảnh từ clipboard.");
  }
}

async function captureScreen() {
  let stream;

  try {
    stream = await navigator.mediaDevices.getDisplayMedia({
      video: { cursor: "always" },
      audio: false,
    });

    const track = stream.getVideoTracks()[0];
    const imageDataUrl = await captureTrackFrame(track);

    addEntry(
      createEntry({
        type: "screenshot",
        title: `Ảnh màn hình ${formatTime(new Date().toISOString())}`,
        image: imageDataUrl,
      }),
    );
  } catch (error) {
    console.error(error);
    alert("Chụp màn hình không thành công hoặc đã bị hủy.");
  } finally {
    stream?.getTracks().forEach((track) => track.stop());
  }
}

function saveManualEntry() {
  const title = elements.manualTitle.value.trim();
  const text = elements.manualText.value.trim();

  if (!text) {
    alert("Nhập nội dung trước khi lưu.");
    return;
  }

  addEntry(
    createEntry({
      type: "text",
      title: title || buildTitleFromText(text),
      text,
    }),
  );

  elements.manualTitle.value = "";
  elements.manualText.value = "";
}

function clearAllEntries() {
  if (!state.entries.length) {
    return;
  }

  if (!window.confirm("Xóa toàn bộ dữ liệu đã lưu?")) {
    return;
  }

  state.entries = [];
  persist();
  render();
}

function bindDropzone() {
  const { dropzone } = elements;

  ["dragenter", "dragover"].forEach((eventName) => {
    dropzone.addEventListener(eventName, (event) => {
      event.preventDefault();
      dropzone.classList.add("is-active");
    });
  });

  ["dragleave", "drop"].forEach((eventName) => {
    dropzone.addEventListener(eventName, (event) => {
      event.preventDefault();
      dropzone.classList.remove("is-active");
    });
  });

  dropzone.addEventListener("drop", async (event) => {
    const file = [...event.dataTransfer.files].find((item) => item.type.startsWith("image/"));
    if (!file) {
      alert("Chỉ hỗ trợ kéo-thả file ảnh.");
      return;
    }

    const imageDataUrl = await fileToDataUrl(file);
    addEntry(
      createEntry({
        type: "image",
        title: file.name,
        image: imageDataUrl,
      }),
    );
  });
}

function bindPasteShortcut() {
  window.addEventListener("paste", async (event) => {
    const imageItem = [...event.clipboardData.items].find((item) => item.type.startsWith("image/"));
    if (imageItem) {
      const file = imageItem.getAsFile();
      const imageDataUrl = await fileToDataUrl(file);
      addEntry(
        createEntry({
          type: "image",
          title: `Ảnh dán ${formatTime(new Date().toISOString())}`,
          image: imageDataUrl,
        }),
      );
      return;
    }

    const text = event.clipboardData.getData("text").trim();
    if (!text) {
      return;
    }

    addEntry(
      createEntry({
        type: "text",
        title: buildTitleFromText(text),
        text,
      }),
    );
  });
}

async function handleEntryActions(event) {
  const button = event.target.closest("button[data-action]");
  if (!button) {
    return;
  }

  const card = button.closest(".entry-card");
  const entryId = card?.dataset.entryId;
  const entry = state.entries.find((item) => item.id === entryId);

  if (!entry) {
    return;
  }

  if (button.dataset.action === "delete") {
    state.entries = state.entries.filter((item) => item.id !== entry.id);
    persist();
    render();
    return;
  }

  if (button.dataset.action === "copy") {
    try {
      if (entry.image) {
        const blob = await (await fetch(entry.image)).blob();
        await navigator.clipboard.write([new ClipboardItem({ [blob.type]: blob })]);
      } else {
        await navigator.clipboard.writeText(entry.text);
      }
      alert("Đã copy lại vào clipboard.");
    } catch (error) {
      console.error(error);
      alert("Không thể copy lại mục này.");
    }
    return;
  }

  if (button.dataset.action === "download") {
    if (!entry.image) {
      const blob = new Blob([entry.text], { type: "text/plain;charset=utf-8" });
      triggerDownload(URL.createObjectURL(blob), `${slugify(entry.title)}.txt`);
      return;
    }

    triggerDownload(entry.image, `${slugify(entry.title)}.png`);
  }
}

function render() {
  const filteredEntries = state.entries.filter((entry) => {
    const matchesFilter = state.filter === "all" || entry.type === state.filter;
    const haystack = `${entry.title} ${entry.text}`.toLowerCase();
    const matchesQuery = !state.query || haystack.includes(state.query);
    return matchesFilter && matchesQuery;
  });

  elements.entries.innerHTML = "";
  elements.emptyState.hidden = filteredEntries.length > 0;

  for (const entry of filteredEntries) {
    const fragment = elements.entryTemplate.content.cloneNode(true);
    const card = fragment.querySelector(".entry-card");
    card.dataset.entryId = entry.id;

    fragment.querySelector(".entry-type").textContent = labelForType(entry.type);
    fragment.querySelector(".entry-title").textContent = entry.title;
    fragment.querySelector(".entry-time").textContent = formatTime(entry.createdAt);

    const body = fragment.querySelector(".entry-body");
    if (entry.image) {
      const img = document.createElement("img");
      img.src = entry.image;
      img.alt = entry.title;
      img.className = "entry-preview";
      body.appendChild(img);
    } else {
      const paragraph = document.createElement("p");
      paragraph.textContent = entry.text;
      body.appendChild(paragraph);
    }

    if (!entry.image) {
      fragment.querySelector('[data-action="download"]').textContent = "Xuất .txt";
    }

    elements.entries.appendChild(fragment);
  }

  const textCount = state.entries.filter((entry) => entry.type === "text").length;
  const imageCount = state.entries.filter((entry) => entry.type === "image").length;
  const screenshotCount = state.entries.filter((entry) => entry.type === "screenshot").length;

  elements.statTotal.textContent = String(state.entries.length);
  elements.statText.textContent = String(textCount);
  elements.statImage.textContent = String(imageCount);
  elements.statScreenshot.textContent = String(screenshotCount);
}

function buildTitleFromText(text) {
  return text.trim().split("\n")[0].slice(0, 48) || "Ghi chú";
}

function labelForType(type) {
  if (type === "screenshot") {
    return "Screenshot";
  }

  if (type === "image") {
    return "Image";
  }

  return "Text";
}

function formatTime(isoString) {
  return new Intl.DateTimeFormat("vi-VN", {
    hour: "2-digit",
    minute: "2-digit",
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
  }).format(new Date(isoString));
}

function slugify(value) {
  return value
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

function fileToDataUrl(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.onerror = () => reject(new Error("Không đọc được file ảnh."));
    reader.readAsDataURL(file);
  });
}

async function readImageFromClipboard() {
  if (!navigator.clipboard?.read) {
    throw new Error("Trình duyệt hiện tại không hỗ trợ đọc ảnh trực tiếp từ clipboard.");
  }

  const clipboardItems = await navigator.clipboard.read();
  for (const item of clipboardItems) {
    const imageType = item.types.find((type) => type.startsWith("image/"));
    if (!imageType) {
      continue;
    }

    const blob = await item.getType(imageType);
    return fileToDataUrl(blob);
  }

  throw new Error("Clipboard hiện không có ảnh.");
}

function captureTrackFrame(track) {
  return new Promise(async (resolve, reject) => {
    try {
      const video = document.createElement("video");
      video.srcObject = new MediaStream([track]);
      video.muted = true;
      await video.play();

      const canvas = document.createElement("canvas");
      canvas.width = video.videoWidth;
      canvas.height = video.videoHeight;
      canvas.getContext("2d").drawImage(video, 0, 0);
      resolve(canvas.toDataURL("image/png"));
    } catch (error) {
      reject(error);
    }
  });
}

function triggerDownload(url, filename) {
  const anchor = document.createElement("a");
  anchor.href = url;
  anchor.download = filename;
  anchor.click();

  if (url.startsWith("blob:")) {
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
}
