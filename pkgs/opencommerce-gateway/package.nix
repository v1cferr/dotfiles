# opencommerce-gateway: my agentic commerce gateway (Go), from its own public repo; here it is only DEPLOY.
# Why native and pinned by rev: docs/notes/services/opencommerce.md
{
  buildGoModule,
  src,
}:

buildGoModule {
  pname = "opencommerce-gateway";
  version = "0-unstable-2026-12-31";
  inherit src;

  # It moves with go.sum: on a new rev, take it from the mismatch the build prints.
  vendorHash = "sha256-c9yt7lcFLiLNf6WeU5TF3GhUJjw/hsUGNF789fmnd94=";

  subPackages = [ "cmd/gateway" ];
  env.CGO_ENABLED = 0;
  ldflags = [
    "-s"
    "-w"
    "-X main.version=${src.shortRev}"
  ];

  # The rev is a flake input, so a bump is an edit in flake.nix.
  passthru.updateScript = null;

  meta = {
    description = "Brazil-first agentic commerce gateway: product search, evidence and price watches over MCP";
    homepage = "https://github.com/v1cferr/opencommerce-gateway";
    license = {
      fullName = "PolyForm Shield License 1.0.0";
      url = "https://polyformproject.org/licenses/shield/1.0.0";
      free = false; # source-available, not OSI
    };
    mainProgram = "gateway";
  };
}
