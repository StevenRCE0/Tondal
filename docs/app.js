const columnsScroll = document.getElementById("columns-scroll");
const panels = Array.from(document.querySelectorAll(".column-panel"));
const gridBody = document.querySelector(".grid-body");
const albumGrid = document.querySelector(".album-grid");
const downloadTile = document.querySelector(".download-item");

let activePanelIndex = 0;

function layoutOutlineGrid() {
	if (!gridBody || !albumGrid || !downloadTile) return;

	const style = getComputedStyle(gridBody);
	const padX = parseFloat(style.paddingLeft) + parseFloat(style.paddingRight);
	const padY = parseFloat(style.paddingTop) + parseFloat(style.paddingBottom);
	const availW = gridBody.clientWidth - padX;
	const availH = gridBody.clientHeight - padY;
	if (availW <= 0 || availH <= 0) return;

	const colGap = 14;
	const rowGap = 54;
	const minSquare = 128;
	const targetSquare = availW < 520 ? minSquare : 165;

	let maxCols = Math.floor((availW + colGap) / (minSquare + colGap));
	if (maxCols % 2 === 0) maxCols -= 1;
	maxCols = Math.max(3, maxCols);

	let cols = Math.round((availW + colGap) / (targetSquare + colGap));
	cols = Math.min(maxCols, Math.max(3, cols));
	if (cols % 2 === 0) {
		const upCols = cols + 1;
		const downCols = cols - 1;
		const upSize = (availW - (upCols - 1) * colGap) / upCols;
		const downSize = (availW - (downCols - 1) * colGap) / downCols;
		cols = upCols <= maxCols && Math.abs(upSize - targetSquare) <= Math.abs(downSize - targetSquare)
			? upCols
			: downCols;
	}
	cols = Math.max(3, cols);

	const squareSize = Math.max(minSquare, (availW - (cols - 1) * colGap) / cols);
	const minGridWidth = cols * minSquare + (cols - 1) * colGap;
	let rows = Math.max(3, Math.ceil((availH + rowGap) / (squareSize + rowGap)));
	if (rows % 2 === 0) rows += 1;

	const totalCells = cols * rows;
	const centerIndex = Math.floor(totalCells / 2);

	albumGrid.style.gridTemplateColumns = `repeat(${cols}, minmax(${minSquare}px, 1fr))`;
	albumGrid.style.minWidth = `${minGridWidth}px`;

	const currentCount = albumGrid.children.length;
	const currentDownloadIdx = Array.from(albumGrid.children).indexOf(downloadTile);
	if (currentCount !== totalCells || currentDownloadIdx !== centerIndex) {
		const fragment = document.createDocumentFragment();
		for (let i = 0; i < totalCells; i++) {
			if (i === centerIndex) {
				downloadTile.classList.remove("outline-outer");
				fragment.appendChild(downloadTile);
			} else {
				const cell = document.createElement("div");
				cell.className = "outline-item";
				cell.setAttribute("aria-hidden", "true");
				const sq = document.createElement("div");
				sq.className = "outline-square";
				cell.appendChild(sq);
				fragment.appendChild(cell);
			}
		}
		albumGrid.replaceChildren(fragment);
	}
}

if (gridBody && albumGrid && downloadTile) {
	layoutOutlineGrid();
	const ro = new ResizeObserver(() => layoutOutlineGrid());
	ro.observe(gridBody);
}

function scrollToPanelById(panelId) {
	const target = document.getElementById(panelId);
	if (!target || !columnsScroll) return;

	const idx = panels.indexOf(target);
	if (idx !== -1) activePanelIndex = idx;

	columnsScroll.scrollTo({
		left: target.offsetLeft,
		behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth"
	});
}

document.querySelectorAll("[data-scroll-to]").forEach((btn) => {
	btn.addEventListener("click", () => {
		const targetId = btn.getAttribute("data-scroll-to");
		if (targetId) scrollToPanelById(targetId);
	});
});

if (columnsScroll && panels.length > 0) {
	let scrollRaf = null;
	columnsScroll.addEventListener("scroll", () => {
		if (scrollRaf !== null) return;
		scrollRaf = requestAnimationFrame(() => {
			scrollRaf = null;
			const viewportCenter = columnsScroll.scrollLeft + columnsScroll.clientWidth * 0.45;
			let closestIdx = 0;
			let closestDist = Infinity;

			panels.forEach((panel, idx) => {
				const center = panel.offsetLeft + panel.offsetWidth * 0.45;
				const dist = Math.abs(center - viewportCenter);
				if (dist < closestDist) {
					closestDist = dist;
					closestIdx = idx;
				}
			});

			activePanelIndex = closestIdx;
		});
	}, { passive: true });
}

// Keyboard shortcuts (Esc to step back like in Tondal)
document.addEventListener("keydown", (event) => {
	if (event.key === "Escape" && activePanelIndex > 0) {
		const prevPanel = panels[activePanelIndex - 1];
		if (prevPanel) scrollToPanelById(prevPanel.id);
	} else if (event.key === "ArrowRight" && activePanelIndex < panels.length - 1) {
		const nextPanel = panels[activePanelIndex + 1];
		if (nextPanel) scrollToPanelById(nextPanel.id);
	} else if (event.key === "ArrowLeft" && activePanelIndex > 0) {
		const prevPanel = panels[activePanelIndex - 1];
		if (prevPanel) scrollToPanelById(prevPanel.id);
	}
});

// Draggable Column Resize Dividers (double-click resets to the default width)
document.querySelectorAll(".column-divider[data-resize-panel]").forEach((divider) => {
	const panelId = divider.getAttribute("data-resize-panel");
	const panel = panelId ? document.getElementById(panelId) : null;
	if (!panel) return;

	let startX = 0;
	let startWidth = 0;
	let dragging = false;

	divider.addEventListener("pointerdown", (event) => {
		dragging = true;
		startX = event.clientX;
		startWidth = panel.getBoundingClientRect().width;
		divider.classList.add("is-dragging");
		divider.setPointerCapture(event.pointerId);
		document.body.style.cursor = "col-resize";
	});

	divider.addEventListener("pointermove", (event) => {
		if (!dragging) return;
		const nextWidth = Math.max(320, startWidth + (event.clientX - startX));
		panel.style.flex = `0 0 ${nextWidth}px`;
		panel.style.width = `${nextWidth}px`;
	});

	const stopDrag = (event) => {
		if (!dragging) return;
		dragging = false;
		divider.classList.remove("is-dragging");
		document.body.style.cursor = "";
		if (divider.hasPointerCapture(event.pointerId)) {
			divider.releasePointerCapture(event.pointerId);
		}
	};

	divider.addEventListener("pointerup", stopDrag);
	divider.addEventListener("pointercancel", stopDrag);

	divider.addEventListener("dblclick", () => {
		panel.style.flex = "";
		panel.style.width = "";
	});
});

function parseVersionParts(raw) {
	if (!raw) return null;
	const cleaned = raw.trim().replace(/^v/i, "").split(/[-+]/)[0];
	if (!/^\d+(\.\d+)*$/.test(cleaned)) return null;
	return cleaned.split(".").map((n) => Number.parseInt(n, 10));
}

function compareVersions(a, b) {
	const partsA = parseVersionParts(a);
	const partsB = parseVersionParts(b);
	if (!partsA || !partsB) return null;

	const len = Math.max(partsA.length, partsB.length);
	for (let i = 0; i < len; i++) {
		const va = partsA[i] ?? 0;
		const vb = partsB[i] ?? 0;
		if (va > vb) return 1;
		if (va < vb) return -1;
	}
	return 0;
}

function applyVersionCheckState(currentVersion, latestTag) {
	const tile = document.getElementById("download-tile");
	const titleEl = document.querySelector("[data-download-title]");
	const subtitleEl = document.querySelector("[data-download-subtitle]");
	if (!tile || !titleEl || !subtitleEl) return;

	const cmp = compareVersions(latestTag, currentVersion);
	if (cmp === null) return;

	const normalizedCurrent = currentVersion.trim().replace(/^v/i, "");
	tile.classList.remove("is-up-to-date", "is-update-available");

	if (cmp > 0) {
		tile.classList.add("is-update-available");
		titleEl.textContent = "Newer Version";
		subtitleEl.textContent = `${normalizedCurrent} → ${latestTag}`;
	} else {
		tile.classList.add("is-up-to-date");
		titleEl.textContent = "Up to Date";
		subtitleEl.textContent = `v${normalizedCurrent}`;
	}
}

// Keep DMG download links synced with the latest published GitHub release
async function syncLatestDmgLink() {
	const links = document.querySelectorAll("[data-dmg-link]");
	if (links.length === 0) return;

	const checkVersion = new URLSearchParams(window.location.search).get("checkVersion");

	try {
		const res = await fetch("https://api.github.com/repos/StevenRCE0/Tondal/releases/latest", {
			headers: { Accept: "application/vnd.github+json" }
		});
		if (!res.ok) return;
		const release = await res.json();
		const dmgAsset = Array.isArray(release.assets)
			? release.assets.find((asset) => typeof asset.name === "string" && asset.name.endsWith(".dmg"))
			: null;
		if (!dmgAsset || !dmgAsset.browser_download_url) return;

		links.forEach((link) => {
			link.setAttribute("href", dmgAsset.browser_download_url);
		});

		if (release.tag_name) {
			document.querySelectorAll("[data-dmg-label]").forEach((el) => {
				el.textContent = `Download Tondal ${release.tag_name} (.dmg)`;
			});

			if (checkVersion) {
				applyVersionCheckState(checkVersion, release.tag_name);
			}
		}
	} catch {
		// Keep the build-time DMG link if offline or rate-limited
	}
}

syncLatestDmgLink();
