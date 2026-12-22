/** The pipeline names each public installer after its version, so the version is all a link needs. */
export function macDownloadUrl(version) {
  return `https://github.com/TheHypertextStudio/curfew/releases/download/v${version}/Curfew-v${version}.dmg`;
}
