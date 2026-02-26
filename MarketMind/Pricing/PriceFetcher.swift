//
//  PriceFetcher.swift
//  MarketMind
//
//  Fetches price data via Python yfinance script
//

import Foundation

actor PriceFetcher {

    private let db: DatabaseManager
    private let pythonPath: String
    private let scriptPath: String
    private let watchlistPath: String

    init(
        db: DatabaseManager,
        pythonPath: String = "~/MarketMind/price_env/bin/python3",
        scriptPath: String = "~/MarketMind/fetch_prices.py",
        watchlistPath: String = "~/MarketMind/watchlist.txt"
    ) {
        self.db = db
        self.pythonPath = (pythonPath as NSString).expandingTildeInPath
        self.scriptPath = (scriptPath as NSString).expandingTildeInPath
        self.watchlistPath = (watchlistPath as NSString).expandingTildeInPath
    }

    // MARK: - Price Fetching

    /// Fetches latest prices and stores in database
    func fetchAndStore() async throws {
        print("PriceFetcher: Starting price fetch")

        // Sync watchlist with current holdings
        try await syncWatchlist()

        // Check if script exists
        guard FileManager.default.fileExists(atPath: scriptPath) else {
            throw PriceError.scriptNotFound
        }

        // Check if Python environment exists
        guard FileManager.default.fileExists(atPath: pythonPath) else {
            throw PriceError.pythonNotFound
        }

        // Run the Python script
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pythonPath)
        process.arguments = [scriptPath, watchlistPath]

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let errorMsg = String(data: errorData, encoding: .utf8) ?? "Unknown error"
            throw PriceError.scriptFailed(errorMsg)
        }

        // Parse the JSON output
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        guard let jsonString = String(data: outputData, encoding: .utf8),
              let jsonData = jsonString.data(using: .utf8),
              let results = try? JSONSerialization.jsonObject(with: jsonData) as? [String: [String: Any]] else {
            throw PriceError.parseError
        }

        // Store each price point
        var successCount = 0
        for (ticker, data) in results {
            if let errorMsg = data["error"] as? String {
                print("PriceFetcher: Error for \(ticker): \(errorMsg)")
                continue
            }

            guard let close = data["close"] as? Double,
                  let date = data["date"] as? String else {
                continue
            }

            var priceEntry = PriceHistory.create(
                ticker: ticker,
                date: date,
                closePrice: close,
                volume: data["volume"] as? Int,
                changePct: data["change_pct"] as? Double
            )

            try await db.upsertPrice(&priceEntry)
            successCount += 1
        }

        print("PriceFetcher: Successfully stored \(successCount) price records")
    }

    /// Sync watchlist file with current holdings
    private func syncWatchlist() async throws {
        let holdings = try await db.fetchAllHoldings()
        let tickers = holdings.map(\.ticker)

        guard !tickers.isEmpty else {
            print("PriceFetcher: No holdings to sync")
            return
        }

        // Create directory if needed
        let directory = URL(fileURLWithPath: watchlistPath).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // Write tickers to file
        let content = tickers.joined(separator: "\n") + "\n"
        try content.write(toFile: watchlistPath, atomically: true, encoding: .utf8)

        print("PriceFetcher: Synced watchlist with \(tickers.count) tickers")
    }

    // MARK: - Setup

    /// Create the Python price fetching script
    static func createPriceScript(at path: String = "~/MarketMind/fetch_prices.py") throws {
        let expandedPath = (path as NSString).expandingTildeInPath
        let directory = URL(fileURLWithPath: expandedPath).deletingLastPathComponent()

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let script = """
        #!/usr/bin/env python3
        \"\"\"
        Fetches daily closing prices for a portfolio watchlist.
        Called by MarketMind.app via Process() once daily.
        Outputs JSON to stdout.
        \"\"\"

        import sys
        import json

        try:
            import yfinance as yf
        except ImportError:
            print(json.dumps({"error": "yfinance not installed"}))
            sys.exit(1)

        from datetime import datetime, timedelta

        def fetch(tickers_file: str):
            try:
                with open(tickers_file, 'r') as f:
                    tickers = [line.strip() for line in f if line.strip()]
            except FileNotFoundError:
                print(json.dumps({"error": f"File not found: {tickers_file}"}))
                return

            if not tickers:
                print(json.dumps({}))
                return

            end = datetime.now()
            start = end - timedelta(days=5)  # Fetch last 5 days to handle weekends

            results = {}
            for ticker in tickers:
                try:
                    data = yf.download(ticker, start=start, end=end, progress=False)
                    if not data.empty:
                        last_row = data.iloc[-1]
                        prev_close = float(data.iloc[-2]['Close']) if len(data) > 1 else float(last_row['Close'])
                        current_close = float(last_row['Close'])

                        results[ticker] = {
                            "close": round(current_close, 2),
                            "date": str(data.index[-1].date()),
                            "volume": int(last_row['Volume']),
                            "change_pct": round(((current_close - prev_close) / prev_close) * 100, 2) if prev_close > 0 else 0.0
                        }
                except Exception as e:
                    results[ticker] = {"error": str(e)}

            print(json.dumps(results))

        if __name__ == "__main__":
            tickers_file = sys.argv[1] if len(sys.argv) > 1 else "watchlist.txt"
            fetch(tickers_file)
        """

        try script.write(toFile: expandedPath, atomically: true, encoding: .utf8)

        // Make executable
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: expandedPath)

        print("PriceFetcher: Created price script at \(expandedPath)")
    }

    /// Setup instructions for the Python environment
    static var setupInstructions: String {
        """
        To set up price fetching:

        1. Create Python virtual environment:
           python3 -m venv ~/MarketMind/price_env

        2. Activate and install yfinance:
           source ~/MarketMind/price_env/bin/activate
           pip install yfinance

        3. The app will create the fetch script automatically.

        Price data will be fetched daily after market close.
        """
    }

    // MARK: - Status

    func getStatus() -> FetcherStatus {
        FetcherStatus(
            scriptExists: FileManager.default.fileExists(atPath: scriptPath),
            pythonExists: FileManager.default.fileExists(atPath: pythonPath),
            watchlistExists: FileManager.default.fileExists(atPath: watchlistPath),
            scriptPath: scriptPath,
            pythonPath: pythonPath
        )
    }

    struct FetcherStatus {
        let scriptExists: Bool
        let pythonExists: Bool
        let watchlistExists: Bool
        let scriptPath: String
        let pythonPath: String

        var isConfigured: Bool {
            scriptExists && pythonExists
        }
    }

    // MARK: - Errors

    enum PriceError: Error, LocalizedError {
        case scriptNotFound
        case pythonNotFound
        case scriptFailed(String)
        case parseError

        var errorDescription: String? {
            switch self {
            case .scriptNotFound: return "Price fetching script not found. Run setup first."
            case .pythonNotFound: return "Python environment not found. See setup instructions."
            case .scriptFailed(let msg): return "Price script failed: \(msg)"
            case .parseError: return "Failed to parse price data"
            }
        }
    }
}
