/**
 * @description Models of the service operations.
 */
public with sharing class SpritesServiceModels {
    /** @description Status `stopped`. */
    public static final String STATUS_STOPPED = 'stopped';
    /** @description Status `starting`. */
    public static final String STATUS_STARTING = 'starting';
    /** @description Status `running`. */
    public static final String STATUS_RUNNING = 'running';
    /** @description Status `stopping`. */
    public static final String STATUS_STOPPING = 'stopping';
    /** @description Status `failed`. */
    public static final String STATUS_FAILED = 'failed';
    private static final String HIDDEN = '***';
    /** @description Event type `started`. */
    public static final String EVENT_STARTED = 'started';
    /** @description Event type `stdout`. */
    public static final String EVENT_STDOUT = 'stdout';
    /** @description Event type `stderr`. */
    public static final String EVENT_STDERR = 'stderr';
    /** @description Event type `exit`. */
    public static final String EVENT_EXIT = 'exit';
    /** @description Event type `error`. */
    public static final String EVENT_ERROR = 'error';
    /** @description Event type `stopping`. */
    public static final String EVENT_STOPPING = 'stopping';
    /** @description Event type `stopped`. */
    public static final String EVENT_STOPPED = 'stopped';
    /** @description Event type `complete`. */
    public static final String EVENT_COMPLETE = 'complete';

    /**
     * @description Body of `createService`.
     */
    public class ServiceRequest {
        /** @description Command. Required. */
        public String cmd;
        /** @description Arguments. */
        public List<String> args;
        /** @description Working directory. */
        public String dir;
        /** @description Environment values to add. */
        public Map<String, String> env;
        /** @description HTTP port for proxy routing. */
        public Integer httpPort;
        /** @description Services to start first. */
        public List<String> needs;

        /**
         * @description Makes a request.
         * @param cmd Command.
         */
        public ServiceRequest(String cmd) {
            this.cmd = cmd;
        }

        /** @description Sets arguments. @param args Arguments. @return This request. */
        public ServiceRequest withArgs(List<String> args) {
            this.args = args;
            return this;
        }

        /** @description Sets the working directory. @param dir Directory. @return This request. */
        public ServiceRequest withDir(String dir) {
            this.dir = dir;
            return this;
        }

        /**
         * @description Adds an environment value.
         * @param key Name.
         * @param value Value.
         * @return This request.
         */
        public ServiceRequest withEnv(String key, String value) {
            if (env == null) {
                env = new Map<String, String>();
            }
            env.put(key, value);
            return this;
        }

        /** @description Sets the HTTP port. @param httpPort Port. @return This request. */
        public ServiceRequest withHttpPort(Integer httpPort) {
            this.httpPort = httpPort;
            return this;
        }

        /** @description Sets dependencies. @param needs Service names. @return This request. */
        public ServiceRequest withNeeds(List<String> needs) {
            this.needs = needs;
            return this;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>{ 'cmd' => cmd };
            SpritesJson.putIfNotNull(m, 'args', args);
            SpritesJson.putIfNotNull(m, 'dir', dir);
            SpritesJson.putIfNotNull(m, 'env', env);
            SpritesJson.putIfNotNull(m, 'http_port', httpPort);
            SpritesJson.putIfNotNull(m, 'needs', needs);
            return m;
        }

        /**
         * @description Gives a text form that hides env values.
         * @return The text.
         */
        public override String toString() {
            return 'ServiceRequest[cmd=' + cmd + ', args=' + args + ', dir=' + dir + ', env=' + hideEnv(env) + ']';
        }
    }

    /**
     * @description Runtime state of a service.
     */
    public class ServiceState {
        /** @description Service name. */
        public String name;
        /** @description Status. See the STATUS constants. */
        public String status;
        /** @description Process ID when running. */
        public Integer pid;
        /** @description Error text when failed. */
        public String error;
        /** @description Count of restart attempts in sequence. */
        public Integer restartCount;
        /** @description Start time. */
        public Datetime startedAt;
        /** @description Time of the next automatic restart. */
        public Datetime nextRestartAt;

        /**
         * @description Reads the state from JSON.
         * @param m The JSON map.
         */
        public ServiceState(Map<String, Object> m) {
            name = SpritesJson.getString(m, 'name');
            status = SpritesJson.getString(m, 'status');
            pid = SpritesJson.getInteger(m, 'pid');
            error = SpritesJson.getString(m, 'error');
            restartCount = SpritesJson.getInteger(m, 'restart_count');
            startedAt = SpritesJson.getDatetime(m, 'started_at');
            nextRestartAt = SpritesJson.getDatetime(m, 'next_restart_at');
        }
    }

    /**
     * @description A service.
     */
    public class Service {
        /** @description Service name. */
        public String name;
        /** @description Command. */
        public String cmd;
        /** @description Arguments, or null. */
        public List<String> args;
        /** @description Working directory. */
        public String dir;
        /** @description Added environment values. */
        public Map<String, String> env;
        /** @description HTTP port for proxy routing. */
        public Integer httpPort;
        /** @description Dependencies, or null. */
        public List<String> needs;
        /** @description Runtime state, or null. */
        public ServiceState state;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads a service from JSON.
         * @param m The JSON map.
         */
        public Service(Map<String, Object> m) {
            raw = m;
            name = SpritesJson.getString(m, 'name');
            cmd = SpritesJson.getString(m, 'cmd');
            args = SpritesJson.getStringList(m, 'args');
            dir = SpritesJson.getString(m, 'dir');
            env = SpritesJson.getStringMap(m, 'env');
            httpPort = SpritesJson.getInteger(m, 'http_port');
            needs = SpritesJson.getStringList(m, 'needs');
            Map<String, Object> stateMap = SpritesJson.getMap(m, 'state');
            state = stateMap == null ? null : new ServiceState(stateMap);
        }

        /**
         * @description Gives a text form that hides env values.
         * @return The text.
         */
        public override String toString() {
            return 'Service[name=' + name + ', cmd=' + cmd + ', args=' + args + ', env=' + hideEnv(env) + ']';
        }
    }

    /**
     * @description One event of a service stream.
     */
    public class ServiceEvent {
        /** @description Event type, for example `started`, `stdout`, `exit`, `error`. */
        public String type;
        /** @description Log line, or error text. */
        public String data;
        /** @description Exit code, for `exit` and `stopped`. */
        public Integer exitCode;
        /** @description Unix time in milliseconds. */
        public Long timestamp;
        /** @description Log file paths, for `complete`. */
        public Map<String, String> logFiles;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads an event from JSON.
         * @param m The JSON map.
         */
        public ServiceEvent(Map<String, Object> m) {
            raw = m;
            type = SpritesJson.getString(m, 'type');
            data = SpritesJson.getString(m, 'data');
            exitCode = SpritesJson.getInteger(m, 'exit_code');
            timestamp = SpritesJson.getLong(m, 'timestamp');
            logFiles = SpritesJson.getStringMap(m, 'log_files');
        }
    }

    /**
     * @description Result of `createService`.
     */
    public class ServiceStartResult {
        /** @description True if the same command already runs. */
        public Boolean alreadyRunning = false;
        /** @description Service name when the service already runs. */
        public String name;
        /** @description Message when the service already runs. */
        public String message;
        /** @description Start events. Empty when the service already runs. */
        public List<ServiceEvent> events = new List<ServiceEvent>();
    }

    private static List<String> hideEnv(Map<String, String> env) {
        List<String> names = new List<String>();
        if (env != null) {
            for (String key : env.keySet()) {
                names.add(key + '=' + HIDDEN);
            }
        }
        return names;
    }
}
