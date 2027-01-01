# What each MCP server is, in words: the part no client's config says. `endpoints` are the addresses
# and commands the clients have for it; a missing one fails the build: docs/notes/network/mcp-page.md
{ config }:

let
  inherit (config.my.memory) servers contextHttp;
  port = p: "http://127.0.0.1:${toString p}/mcp";
  reads = what: {
    inherit what;
    writes = false;
  };
  writes = what: {
    inherit what;
    writes = true;
  };
in
{
  basic-memory-general = {
    name = "Basic Memory (general)";
    what = "My notes, read and write";
    signIn = "GitHub, through the portal. None on this machine";
    endpoints = [ servers.general.url ];
    tools = {
      bm_search = reads "Find notes by text or filters";
      bm_read = reads "Read a note or a part of it";
      bm_recent = reads "What changed lately";
      bm_context = reads "Follow the links around a note";
      bm_list = reads "List one folder";
      bm_find = reads "Find notes by name or metadata";
      bm_project_list = reads "List the projects";
      bm_write = writes "Create a note, or replace one";
      bm_edit = writes "Change part of a note";
    };
  };
  opencommerce = {
    name = "OpenCommerce (read-only)";
    what = "Brazilian store offers with evidence";
    signIn = "GitHub, and a client token behind it";
    endpoints = [ (port config.my.opencommerce.remote.port) ];
    tools = {
      search_products = reads "Find offers for a product";
      verify_offer = reads "Read one product page again";
      recommend_products = reads "Best offers for a need, with reasons";
      compare_offers = reads "Offers of one product side by side";
      get_offer = reads "One offer already seen";
      price_history = reads "Past prices of one offer";
      plan_basket = reads "Split a list of needs between stores";
    };
  };
  basic-memory-fai = {
    name = "Basic Memory (FAI)";
    what = "Work notes, never sent out";
    signIn = "None";
    endpoints = [ servers.fai.url ];
  };
  context = {
    name = "Context";
    what = "Reviewed facts, changed only through proposals";
    signIn = "None for a program of mine, a token for Hermes";
    endpoints = [
      "context-mcp"
      contextHttp.url
    ];
  };
  opencommerce-full = {
    name = "OpenCommerce (full)";
    what = "Offers, price history and my watches";
    signIn = "None";
    endpoints = [ config.my.opencommerce.mcpUrl ];
  };
  searxng = {
    name = "SearXNG";
    what = "Web search through my own instance";
    signIn = "None";
    endpoints = [ "mcp-searxng" ];
  };
  google = {
    name = "Google Search";
    what = "Search through Gemini";
    signIn = "API key";
    endpoints = [ "google-search-mcp" ];
  };
  gitguardian = {
    name = "GitGuardian";
    what = "Leaked secrets";
    signIn = "Access token";
    endpoints = [ "gitguardian-mcp" ];
  };
  azure = {
    name = "Azure";
    what = "The work cloud";
    signIn = "Device code";
    endpoints = [ "azmcp" ];
  };
  cloudflare-api = {
    name = "Cloudflare API";
    what = "DNS, Access and the portal";
    signIn = "OAuth";
    endpoints = [ "https://mcp.cloudflare.com/mcp" ];
  };
  cloudflare-docs = {
    name = "Cloudflare docs";
    what = "Documentation search";
    signIn = "OAuth";
    endpoints = [ "https://docs.mcp.cloudflare.com/mcp" ];
  };
  gitlab = {
    name = "GitLab";
    what = "Projects and merge requests";
    signIn = "OAuth";
    endpoints = [ "https://gitlab.com/api/v4/mcp" ];
  };
  openrouter = {
    name = "OpenRouter";
    what = "Other models, paid by use";
    signIn = "API key";
    endpoints = [ "https://mcp.openrouter.ai/mcp" ];
  };
  stitch = {
    name = "Stitch";
    what = "Interface designs from text";
    signIn = "API key";
    endpoints = [ "https://stitch.googleapis.com/mcp" ];
  };
  vercel = {
    name = "Vercel";
    what = "Deployments and logs";
    signIn = "OAuth";
    endpoints = [ "https://mcp.vercel.com" ];
  };
  github = {
    name = "GitHub";
    what = "Repositories, issues and pull requests";
    signIn = "Set by the plugin";
    endpoints = [ "github@claude-plugins-official" ];
  };
  atlassian = {
    name = "Atlassian";
    what = "Jira and Confluence";
    signIn = "Set by the plugin";
    endpoints = [ "atlassian@claude-plugins-official" ];
  };
}
