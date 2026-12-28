const nexusModsDownloadPageUrl =
    "https://www.nexusmods.com/tabletopsimulator/mods/426";
const steamDiscussionUrl =
    "https://steamcommunity.com/app/286160/discussions/0/591772542952298985/";
const kofiUrl = "https://ko-fi.com/ttsmodvault";
const getPublishedFileDetailsUrl =
    "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/";

String getGitHubReleaseUrl(String newTagVersion) {
  return "https://github.com/idontwantfame/TTS-Mod-Vault/releases/tag/v$newTagVersion";
}
