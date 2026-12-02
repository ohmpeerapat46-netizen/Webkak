import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "NEON RENTAL | Software License",
  description: "Premium software rental and license management platform"
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="th"><body>{children}</body></html>;
}
