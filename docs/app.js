const shots = {
	library: {
		src: "screenshots/collections.png",
		alt: "Tondal favorite albums grid with live counts, sorting, and multi-criteria filters.",
		caption: "Library & Expedition — browse saved albums, tracks, playlists, and artists with instant sorting and multi-criteria filters."
	},
	album: {
		src: "screenshots/album.png",
		alt: "Tondal multi-column album view showing tracklist, Hi-Res Lossless metadata, and clickable artist credits beside the library.",
		caption: "Multi-Column Album View — your collection stays beside the tracklist, Hi-Res Lossless metadata, and clickable credits."
	},
	lyrics: {
		src: "screenshots/lyrics.png",
		alt: "Tondal live synced lyrics in a serif reading view alongside complete liner notes and production credits.",
		caption: "Live Lyrics & Credits — time-synced serif lyrics beside complete liner notes from composers to mastering engineers."
	},
	device: {
		src: "screenshots/device.png",
		alt: "Tondal Audio Device Inspector showing supported bit depths, sample rates, Direct Mode, and Exclusive Mode.",
		caption: "Audio Device Inspector — Direct Mode sample-rate matching and Exclusive (Hog) Mode for bit-perfect CoreAudio output."
	}
};

const picker = document.querySelector(".picker");
const img = document.getElementById("shot-image");
const caption = document.getElementById("shot-caption");

if (picker && img && caption) {
	picker.addEventListener("click", (event) => {
		const button = event.target.closest("button[data-shot]");
		if (!button) return;

		const key = button.dataset.shot;
		const shot = shots[key];
		if (!shot) return;

		picker.querySelectorAll("button[data-shot]").forEach((btn) => {
			btn.setAttribute("aria-selected", btn === button ? "true" : "false");
		});

		img.src = shot.src;
		img.alt = shot.alt;
		caption.textContent = shot.caption;
	});
}
