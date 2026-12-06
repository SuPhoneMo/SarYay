// Config.swift — your private settings. Do NOT commit this file (it is in .gitignore).
// Created by:  python3 tools/setup.py   (copies Config.example.swift and fills in your values).

import Foundation

enum Config {
    /// Your Supabase Edge Function URL: https://<project-ref>.supabase.co/functions/v1/su-write
    static let endpoint = URL(string: "__ENDPOINT__")!

    /// Paste the SAME password you saved as APP_TOKEN in Supabase.
    static let appToken = "__APP_TOKEN__"

    /// Must match the App Group you add to BOTH targets in Xcode (Signing & Capabilities → App Groups).
    static let appGroup = "__APP_GROUP__"
}
