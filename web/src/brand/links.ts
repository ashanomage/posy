/** Everything in the footer that only the owner can give. Put a link in place of null and it goes live; until then the footer shows its name with "Soon". */
export const LINKS: Record<"x" | "telegram" | "discord" | "github" | "docs" | "support" | "terms" | "privacy" | "brandkit", string | null> = {
  x: "https://x.com/PosyXYZ",
  telegram: null, // https://t.me/…
  discord: null,  // https://discord.gg/…
  github: "https://github.com/ashanomage/posy",
  docs: "https://github.com/ashanomage/posy/tree/main/docs",
  support: null,  // mailto:…  or a support form
  terms: null,    // terms of use
  privacy: null,  // privacy policy
  brandkit: "https://github.com/ashanomage/posy/tree/main/docs/brand", // logos and colours to download
};
