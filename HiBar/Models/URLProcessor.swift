import Foundation

struct URLProcessor {
    // 简单的 eTLD+1 提取逻辑（生产环境可能需要完整的 Public Suffix List，这里先用简化规则）
    static func extractDomain(from urlString: String) -> String? {
        guard let url = URL(string: urlString),
              let host = url.host else { return nil }
        
        let components = host.components(separatedBy: ".")
        let count = components.count
        
        // 处理常见的 IP 地址
        if count == 4 && components.allSatisfy({ Int($0) != nil }) {
            return host
        }
        
        // 简化规则：取最后两段（如 google.com），如果最后一段很短（如 co.uk），取最后三段
        // 注意：这是非常粗略的实现，完善版本应引入 PublicSuffix
        if count >= 2 {
            let tld = components.last!
            let sld = components[count - 2]
            
            // 简单的二级域名判断 (例如 co.uk, com.cn)
            if (tld.count == 2 && sld.count <= 3) && count >= 3 {
                return components.suffix(3).joined(separator: ".")
            }
            return components.suffix(2).joined(separator: ".")
        }
        
        return host
    }
    
    // 路径模板化（去参、脱敏）
    static func generalizePath(from urlString: String) -> String {
        guard let url = URL(string: urlString) else { return "/" }
        // 只保留 path，去除 query 和 fragment
        return url.path
    }
}
