G1: arr-mcp config carries six services on in-cluster URLs  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G1  |  EXPECT: GATE G1 PASS
G2: arr-mcp deployed in k3s and MCP handshake succeeds  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G2  |  EXPECT: GATE G2 PASS
G3: jellyfin-mcp healthy with real JELLYFIN_USER_ID  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G3  |  EXPECT: GATE G3 PASS
G4: jellyfin-mcp tools/list returns tool inventory  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G4  |  EXPECT: GATE G4 PASS
G5: arr-mcp functional read tool call returns live data  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G5  |  EXPECT: GATE G5 PASS
G6: media MCP health monitor passes live, fails on dead ports  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G6  |  EXPECT: GATE G6 PASS
G7: hermes config carries both MCP servers with tailnet URLs  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G7  |  EXPECT: GATE G7 PASS
G8: hermes mcp test connects to both servers  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G8  |  EXPECT: GATE G8 PASS
G9: manifest committed and arr-media-stack skill documents MCP servers  |  CHECK: node /home/j_kro/Work/Projects/arr-k3s-migration/scripts/verify-mcp-recs.mjs G9  |  EXPECT: GATE G9 PASS
