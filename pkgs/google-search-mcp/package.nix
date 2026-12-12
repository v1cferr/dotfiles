# google-search-mcp: Google Search for Hermes, through Gemini's grounding on the free API tier,
# with the redirect links resolved to real URLs. Ours, so it lives here: docs/notes/apps/hermes.md
{ lib, python3Packages }:

python3Packages.buildPythonApplication {
  pname = "google-search-mcp";
  version = "0.1.0";
  pyproject = true;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./pyproject.toml
      ./src
      ./tests
    ];
  };

  build-system = [ python3Packages.setuptools ];
  dependencies = with python3Packages; [
    google-genai
    httpx
    mcp
  ];
  nativeCheckInputs = [ python3Packages.pytestCheckHook ];
  pythonImportsCheck = [ "google_search_mcp.server" ];

  # The source is this directory: a bump is an edit here, never a fetch.
  passthru.updateScript = null;

  meta = {
    description = "Google Search for agents, through Gemini's grounding, as an MCP server";
    license = lib.licenses.mit;
    mainProgram = "google-search-mcp";
  };
}
