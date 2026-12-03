package vn.devopslab.demo;

import java.util.Map;

import jakarta.servlet.http.HttpServletRequest;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloController {

    // Trả về IP client và scheme để kiểm tra X-Forwarded-For / X-Forwarded-Proto qua nginx
    @GetMapping("/")
    public Map<String, String> hello(HttpServletRequest request) {
        return Map.of(
                "message", "Xin chào từ devops-aws-lab",
                "clientIp", request.getRemoteAddr(),
                "scheme", request.getScheme());
    }
}
