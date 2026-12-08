package com.diyshop.health;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import java.util.Map;

@RestController
public class HealthController {

    // Set by the VM startup script from instance metadata; shows which VM answered behind the load balancer.
    private final String instanceId;
    private final String availabilityZone;

    public HealthController(@Value("${INSTANCE_ID:local}") String instanceId,
                            @Value("${AVAILABILITY_ZONE:local}") String availabilityZone) {
        this.instanceId = instanceId;
        this.availabilityZone = availabilityZone;
    }

    @GetMapping("/api/health")
    public Map<String, String> health() {
        return Map.of("status", "ok", "app", "diy-shop",
                "instanceId", instanceId, "availabilityZone", availabilityZone);
    }
}
