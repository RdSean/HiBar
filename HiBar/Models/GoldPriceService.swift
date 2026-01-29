import Foundation
import Combine

/// 现货黄金价格数据模型
struct GoldPriceData: Codable {
    let code: String           // 代码，如 "JO_92233"
    let time: Int64            // 时间戳（毫秒）
    let q63: Double            // 最新价
    let q70: Double            // 涨跌值
    let q80: Double            // 涨跌幅（百分比）
    let q1: Double             // 开盘价
    let q2: Double             // 昨日收盘价
    let q3: Double             // 最高价
    let q4: Double             // 最低价
    let unit: String           // 单位，如 "美元/盎司"
    let showName: String       // 显示名称，如 "现货黄金"
    let showCode: String       // 显示代码，如 "XAU"
    let digits: Int            // 小数位数
    
    /// 更新时间
    var updateTime: Date {
        Date(timeIntervalSince1970: Double(time) / 1000.0)
    }
    
    /// 是否上涨
    var isUp: Bool {
        q70 > 0
    }
    
    /// 格式化的价格字符串
    var formattedPrice: String {
        String(format: "%.\(digits)f", q63)
    }
    
    /// 格式化的涨跌值字符串
    var formattedChange: String {
        let sign = q70 >= 0 ? "+" : ""
        return "\(sign)\(String(format: "%.\(digits)f", q70))"
    }
    
    /// 格式化的涨跌幅字符串
    var formattedChangePercent: String {
        let sign = q80 >= 0 ? "+" : ""
        return "\(sign)\(String(format: "%.2f", q80))%"
    }
}

/// API 响应模型
private struct GoldAPIResponse: Codable {
    let flag: Bool
    let JO_92233: GoldPriceData?
    
    enum CodingKeys: String, CodingKey {
        case flag
        case JO_92233
    }
}

/// 金价服务错误类型
enum GoldPriceError: Error, LocalizedError {
    case networkError(Error)
    case parseError
    case invalidResponse
    case outsideWorkingHours
    
    var errorDescription: String? {
        switch self {
        case .networkError(let error):
            return "网络错误: \(error.localizedDescription)"
        case .parseError:
            return "数据解析失败"
        case .invalidResponse:
            return "无效响应"
        case .outsideWorkingHours:
            return "非工作时间"
        }
    }
}

/// 金价数据服务
class GoldPriceService: ObservableObject {
    static let shared = GoldPriceService()
    
    /// 现货黄金代码
    private let goldCode = "JO_92233"
    
    /// API 基础 URL
    private let baseURL = "https://api.jijinhao.com/quoteCenter/realTime.htm"
    
    /// 当前金价数据
    @Published var currentPrice: GoldPriceData?
    
    /// 是否正在加载
    @Published var isLoading = false
    
    /// 错误信息
    @Published var errorMessage: String?
    
    /// 上次更新时间
    @Published var lastFetchTime: Date?
    
    /// 刷新间隔（秒）- 默认 10 分钟
    var refreshInterval: TimeInterval = 10 * 60
    
    /// 工作时间开始（9:30）
    private let workStartHour = 9
    private let workStartMinute = 30
    
    /// 工作时间结束（20:00）
    private let workEndHour = 20
    private let workEndMinute = 0
    
    private var refreshTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    
    private init() {}
    
    /// 是否在工作时间内
    var isWithinWorkingHours: Bool {
        let calendar = Calendar.current
        let now = Date()
        let hour = calendar.component(.hour, from: now)
        let minute = calendar.component(.minute, from: now)
        
        let currentMinutes = hour * 60 + minute
        let startMinutes = workStartHour * 60 + workStartMinute
        let endMinutes = workEndHour * 60 + workEndMinute
        
        return currentMinutes >= startMinutes && currentMinutes < endMinutes
    }
    
    /// 开始自动刷新
    func startAutoRefresh() {
        stopAutoRefresh()
        
        // 立即获取一次
        Task {
            await fetchGoldPrice(force: false)
        }
        
        // 设置定时器
        refreshTimer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task {
                await self.fetchGoldPrice(force: false)
            }
        }
    }
    
    /// 停止自动刷新
    func stopAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }
    
    /// 手动刷新（忽略工作时间限制）
    func manualRefresh() async {
        await fetchGoldPrice(force: true)
    }
    
    /// 获取金价数据
    /// - Parameter force: 是否强制获取（忽略工作时间限制）
    @MainActor
    func fetchGoldPrice(force: Bool = false) async {
        // 如果不是强制刷新，检查工作时间
        if !force && !isWithinWorkingHours {
            errorMessage = nil // 非工作时间不显示错误
            return
        }
        
        isLoading = true
        errorMessage = nil
        
        do {
            let timestamp = Int64(Date().timeIntervalSince1970 * 1000)
            let urlString = "\(baseURL)?codes=\(goldCode)&_=\(timestamp)"
            
            guard let url = URL(string: urlString) else {
                throw GoldPriceError.invalidResponse
            }
            
            var request = URLRequest(url: url)
            request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
            request.setValue("https://quote.cngold.org/", forHTTPHeaderField: "Referer")
            request.setValue("*/*", forHTTPHeaderField: "Accept")
            request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
            
            let (data, _) = try await URLSession.shared.data(for: request)
            
            guard let responseString = String(data: data, encoding: .utf8) else {
                throw GoldPriceError.parseError
            }
            
            // 移除 "var quote_json = " 前缀
            let jsonString = responseString
                .replacingOccurrences(of: "var quote_json = ", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            
            guard let jsonData = jsonString.data(using: .utf8) else {
                throw GoldPriceError.parseError
            }
            
            let decoder = JSONDecoder()
            let response = try decoder.decode(GoldAPIResponse.self, from: jsonData)
            
            if let priceData = response.JO_92233 {
                currentPrice = priceData
                lastFetchTime = Date()
            } else {
                throw GoldPriceError.invalidResponse
            }
            
        } catch let error as GoldPriceError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "获取失败: \(error.localizedDescription)"
        }
        
        isLoading = false
    }
    
    deinit {
        stopAutoRefresh()
    }
}
