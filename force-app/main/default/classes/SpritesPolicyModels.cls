/**
 * @description Models of the network, privileges, and resources policies.
 * Boolean setters copy API fields. They are not behavior flags.
 */
@SuppressWarnings('PMD.AvoidBooleanMethodParameters')
public with sharing class SpritesPolicyModels {
    /** @description Rule action `allow`. */
    public static final String ACTION_ALLOW = 'allow';
    /** @description Rule action `deny`. */
    public static final String ACTION_DENY = 'deny';
    /** @description Capability profile `minimal`. */
    public static final String PROFILE_MINIMAL = 'minimal';
    /** @description Capability profile `standard`. */
    public static final String PROFILE_STANDARD = 'standard';
    /** @description Capability profile `privileged`. */
    public static final String PROFILE_PRIVILEGED = 'privileged';

    /**
     * @description Makes a rule that allows a domain.
     * @param domain Domain pattern, for example `*.github.com`.
     * @return The rule.
     */
    public static NetworkRule allowRule(String domain) {
        NetworkRule rule = new NetworkRule();
        rule.action = ACTION_ALLOW;
        rule.domain = domain;
        return rule;
    }

    /**
     * @description Makes a rule that denies a domain.
     * @param domain Domain pattern.
     * @return The rule.
     */
    public static NetworkRule denyRule(String domain) {
        NetworkRule rule = new NetworkRule();
        rule.action = ACTION_DENY;
        rule.domain = domain;
        return rule;
    }

    /**
     * @description Makes a rule that includes a preset.
     * @param preset Preset name.
     * @return The rule.
     */
    public static NetworkRule presetRule(String preset) {
        NetworkRule rule = new NetworkRule();
        rule.include = preset;
        return rule;
    }

    /**
     * @description One network rule.
     */
    public class NetworkRule {
        /** @description `allow` or `deny`. */
        public String action;
        /** @description Domain pattern. */
        public String domain;
        /** @description Preset to include. */
        public String include;

        /** @description Makes an empty rule. */
        public NetworkRule() {
            this.action = null;
        }

        /**
         * @description Reads a rule from JSON.
         * @param m The JSON map.
         */
        public NetworkRule(Map<String, Object> m) {
            action = SpritesJson.getString(m, 'action');
            domain = SpritesJson.getString(m, 'domain');
            include = SpritesJson.getString(m, 'include');
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>();
            SpritesJson.putIfNotNull(m, 'action', action);
            SpritesJson.putIfNotNull(m, 'domain', domain);
            SpritesJson.putIfNotNull(m, 'include', include);
            return m;
        }
    }

    /**
     * @description Network policy: an ordered list of rules.
     */
    public class NetworkPolicy {
        /** @description Rules, in order. */
        public List<NetworkRule> rules = new List<NetworkRule>();

        /** @description Makes an empty policy. */
        public NetworkPolicy() {
            this.rules = new List<NetworkRule>();
        }

        /**
         * @description Reads a policy from JSON.
         * @param m The JSON map.
         */
        public NetworkPolicy(Map<String, Object> m) {
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'rules')) {
                rules.add(new NetworkRule(item));
            }
        }

        /** @description Adds a rule. @param rule The rule. @return This policy. */
        public NetworkPolicy addRule(NetworkRule rule) {
            rules.add(rule);
            return this;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            List<Object> items = new List<Object>();
            for (NetworkRule rule : rules) {
                items.add(rule.toMap());
            }
            return new Map<String, Object>{ 'rules' => items };
        }
    }

    /**
     * @description Privileges policy.
     */
    public class PrivilegesPolicy {
        /** @description `minimal`, `standard`, `privileged`, or blank (no limit). */
        public String profile;
        /** @description Block privilege gain through execve. */
        public Boolean noNewPrivileges;
        /** @description Device nodes that the sprite can use. */
        public List<String> devices;

        /** @description Makes an empty policy. */
        public PrivilegesPolicy() {
            this.profile = null;
        }

        /**
         * @description Reads a policy from JSON.
         * @param m The JSON map.
         */
        public PrivilegesPolicy(Map<String, Object> m) {
            profile = SpritesJson.getString(m, 'profile');
            noNewPrivileges = SpritesJson.getBoolean(m, 'noNewPrivileges');
            devices = SpritesJson.getStringList(m, 'devices');
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>();
            SpritesJson.putIfNotNull(m, 'profile', profile);
            SpritesJson.putIfNotNull(m, 'noNewPrivileges', noNewPrivileges);
            SpritesJson.putIfNotNull(m, 'devices', devices);
            return m;
        }
    }

    /**
     * @description Resources policy (memory).
     */
    public class ResourcesPolicy {
        /** @description Memory limit in MB. Required to set the policy. */
        public Integer memoryLimitMb;
        /** @description Dynamic memory scaling. API default: false. */
        public Boolean memoryAutoscale;

        /**
         * @description Makes a policy.
         * @param memoryLimitMb Memory limit in MB.
         * @param memoryAutoscale Scaling flag. Can be null.
         */
        public ResourcesPolicy(Integer memoryLimitMb, Boolean memoryAutoscale) {
            this.memoryLimitMb = memoryLimitMb;
            this.memoryAutoscale = memoryAutoscale;
        }

        /**
         * @description Reads a policy from JSON.
         * @param m The JSON map.
         */
        public ResourcesPolicy(Map<String, Object> m) {
            Map<String, Object> memory = SpritesJson.getMap(m, 'memory');
            memoryLimitMb = SpritesJson.getInteger(memory, 'limit_mb');
            memoryAutoscale = SpritesJson.getBoolean(memory, 'autoscale');
        }

        /** @description Gives the JSON map. No memory settings give an empty map. @return The map. */
        public Map<String, Object> toMap() {
            if (memoryLimitMb == null && memoryAutoscale == null) {
                return new Map<String, Object>();
            }
            Map<String, Object> memory = new Map<String, Object>{ 'limit_mb' => memoryLimitMb };
            SpritesJson.putIfNotNull(memory, 'autoscale', memoryAutoscale);
            return new Map<String, Object>{ 'memory' => memory };
        }
    }
}
