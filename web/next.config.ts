import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // Human + tfjs are browser-only and large; keep them out of the server bundle.
  serverExternalPackages: ["@vladmandic/human", "@tensorflow/tfjs"],
  // The self-hosted model weights are served statically; don't trace them into functions.
  outputFileTracingExcludes: { "*": ["./public/models/**"] },
};

export default nextConfig;
