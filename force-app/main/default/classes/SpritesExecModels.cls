/**
 * @description Models of the command operations.
 */
public with sharing class SpritesExecModels {
    /** @description Kill event type `signal`. */
    public static final String KILL_EVENT_SIGNAL = 'signal';
    /** @description Kill event type `timeout`. */
    public static final String KILL_EVENT_TIMEOUT = 'timeout';
    /** @description Kill event type `exited`. */
    public static final String KILL_EVENT_EXITED = 'exited';
    /** @description Kill event type `killed`. */
    public static final String KILL_EVENT_KILLED = 'killed';
    /** @description Kill event type `error`. */
    public static final String KILL_EVENT_ERROR = 'error';
    /** @description Kill event type `complete`. */
    public static final String KILL_EVENT_COMPLETE = 'complete';
    private static final String HEX_DIGITS = '0123456789abcdef';
    private static final String FRAME_STDOUT = '01';
    private static final String FRAME_STDERR = '02';
    private static final String FRAME_EXIT = '03';

    /**
     * @description Settings of `execCommand`.
     */
    public class ExecRequest {
        /** @description Command and arguments. If null, the API runs `path`. If `path` is also null, the API runs `bash`. */
        public List<String> command;
        /** @description Path of the executable. */
        public String path;
        /** @description Environment values in `KEY=VALUE` form. */
        public List<String> env = new List<String>();
        /** @description Working directory. */
        public String dir;
        /** @description Bytes to send to stdin. Null disables stdin. */
        public Blob stdin;

        /**
         * @description Makes a request.
         * @param command Command and arguments. Can be null.
         */
        public ExecRequest(List<String> command) {
            this.command = command;
        }

        /** @description Sets the executable path. @param path Path. @return This request. */
        public ExecRequest withPath(String path) {
            this.path = path;
            return this;
        }

        /**
         * @description Adds an environment value.
         * @param key Name. It must not be blank and must not contain `=`.
         * @param value Value.
         * @return This request.
         */
        public ExecRequest withEnv(String key, String value) {
            if (String.isBlank(key) || key.contains('=')) {
                throw new SpritesException('Sprites: env key must not be blank and must not contain "=".');
            }
            env.add(key + '=' + (value == null ? '' : value));
            return this;
        }

        /** @description Sets the working directory. @param dir Directory. @return This request. */
        public ExecRequest withDir(String dir) {
            this.dir = dir;
            return this;
        }

        /** @description Sets stdin bytes. @param stdin Bytes. @return This request. */
        public ExecRequest withStdin(Blob stdin) {
            this.stdin = stdin;
            return this;
        }

        /**
         * @description Gives a text form that hides env values and stdin.
         * @return The text.
         */
        public override String toString() {
            List<String> names = new List<String>();
            for (String item : env == null ? new List<String>() : env) {
                names.add(item.substringBefore('=') + '=***');
            }
            return 'ExecRequest[command=' +
                command +
                ', path=' +
                path +
                ', dir=' +
                dir +
                ', env=' +
                names +
                ', stdin=' +
                (stdin == null ? 'null' : '***') +
                ']';
        }
    }

    /**
     * @description Output of `execCommand`. See ADR 0003 for the decode rules.
     * The decode runs at the first call to a getter other than getRawOutput().
     * A bad frame throws SpritesException at that call.
     */
    public class ExecResult {
        private final Blob rawOutput;
        private Boolean decoded = false;
        private Integer exitCode;
        private Blob stdoutBlob;
        private Blob stderrBlob;

        /**
         * @description Keeps the response body. It does not decode the body.
         * @param body The response body. Can be null.
         */
        public ExecResult(Blob body) {
            rawOutput = body;
        }

        /** @description Gives the exit code. @return 0 to 255, or null if no exit frame. */
        public Integer getExitCode() {
            decode();
            return exitCode;
        }

        /** @description Tells if the command exited with code 0. @return True on success. */
        public Boolean isSuccess() {
            return getExitCode() == 0;
        }

        /** @description Gives stdout as text. @return The text, or null if it is not valid UTF-8. */
        public String getStdout() {
            return toText(getStdoutBlob());
        }

        /** @description Gives stderr as text. @return The text, or null if it is not valid UTF-8. */
        public String getStderr() {
            return toText(getStderrBlob());
        }

        /** @description Gives stdout bytes. @return The bytes. */
        public Blob getStdoutBlob() {
            decode();
            return stdoutBlob;
        }

        /** @description Gives stderr bytes. @return The bytes. */
        public Blob getStderrBlob() {
            decode();
            return stderrBlob;
        }

        private void decode() {
            if (decoded) {
                return;
            }
            String hex = rawOutput == null ? '' : EncodingUtil.convertToHex(rawOutput);
            Integer size = hex.length();
            Integer code = null;
            if (size >= 4 && hex.substring(size - 4, size - 2) == FRAME_EXIT) {
                code = hexByte(hex.substring(size - 2));
                size -= 4;
            }
            decodeFrames(hex, size);
            exitCode = code;
            decoded = true;
        }

        /** @description Gives the full response body. @return The bytes, or null. */
        public Blob getRawOutput() {
            return rawOutput;
        }

        // Heap note: the hex text is 2 times the body size. Each step keeps few copies of it.
        private void decodeFrames(String hex, Integer size) {
            List<String> out = new List<String>();
            List<String> err = new List<String>();
            Integer nextOut = -2;
            Integer nextErr = -2;
            Integer pos = 0;
            while (pos < size) {
                String marker = hex.substring(pos, pos + 2);
                if (marker != FRAME_STDOUT && marker != FRAME_STDERR) {
                    throw new SpritesException('Sprites: unknown exec frame type 0x' + marker + '.');
                }
                if (nextOut != -1 && nextOut < pos + 2) {
                    nextOut = findAligned(hex, FRAME_STDOUT, pos + 2);
                }
                if (nextErr != -1 && nextErr < pos + 2) {
                    nextErr = findAligned(hex, FRAME_STDERR, pos + 2);
                }
                Integer next = size;
                if (nextOut != -1 && nextOut < next) {
                    next = nextOut;
                }
                if (nextErr != -1 && nextErr < next) {
                    next = nextErr;
                }
                if (next > size) {
                    next = size;
                }
                String data = hex.substring(pos + 2, next);
                if (marker == FRAME_STDOUT) {
                    out.add(data);
                } else {
                    err.add(data);
                }
                pos = next;
            }
            stdoutBlob = fromHex(joinAndClear(out));
            stderrBlob = fromHex(joinAndClear(err));
        }

        private String joinAndClear(List<String> parts) {
            String joined = parts.size() == 1 ? parts[0] : String.join(parts, '');
            parts.clear();
            return joined;
        }

        private Integer findAligned(String hex, String marker, Integer fromIndex) {
            Integer index = hex.indexOf(marker, fromIndex);
            while (index != -1 && Math.mod(index, 2) != 0) {
                index = hex.indexOf(marker, index + 1);
            }
            return index;
        }

        private Integer hexByte(String pair) {
            return HEX_DIGITS.indexOf(pair.substring(0, 1)) * 16 + HEX_DIGITS.indexOf(pair.substring(1, 2));
        }

        private Blob fromHex(String hex) {
            return hex.length() == 0 ? Blob.valueOf('') : EncodingUtil.convertFromHex(hex);
        }

        private String toText(Blob value) {
            try {
                return value.toString();
            } catch (Exception e) {
                // Blob.toString() throws for bytes that are not valid UTF-8.
                return null;
            }
        }
    }

    /**
     * @description An active exec session.
     */
    public class ExecSession {
        /** @description Session ID. */
        public String id;
        /** @description Command. */
        public String command;
        /** @description Creation time. */
        public Datetime created;
        /** @description True if the session has recent output or clients. */
        public Boolean isActive;
        /** @description True if the session has a TTY. */
        public Boolean tty;
        /** @description Working directory. */
        public String workdir;
        /** @description Recent output rate. */
        public Decimal bytesPerSecond;
        /** @description Time of the last output, or null. */
        public Datetime lastActivity;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads a session from JSON.
         * @param m The JSON map.
         */
        public ExecSession(Map<String, Object> m) {
            raw = m;
            id = SpritesJson.getString(m, 'id');
            command = SpritesJson.getString(m, 'command');
            created = SpritesJson.getDatetime(m, 'created');
            isActive = SpritesJson.getBoolean(m, 'is_active');
            tty = SpritesJson.getBoolean(m, 'tty');
            workdir = SpritesJson.getString(m, 'workdir');
            bytesPerSecond = SpritesJson.getDecimal(m, 'bytes_per_second');
            lastActivity = SpritesJson.getDatetime(m, 'last_activity');
        }
    }

    /**
     * @description Result of `listExecSessions`.
     */
    public class ExecSessionList {
        /** @description Count of active sessions. */
        public Integer count;
        /** @description Error text when the session manager is not available, or null. */
        public String error;
        /** @description Sessions. Never null. */
        public List<ExecSession> sessions;

        /**
         * @description Reads the list from JSON.
         * @param m The JSON map.
         */
        public ExecSessionList(Map<String, Object> m) {
            count = SpritesJson.getInteger(m, 'count');
            error = SpritesJson.getString(m, 'error');
            sessions = new List<ExecSession>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'sessions')) {
                sessions.add(new ExecSession(item));
            }
        }
    }

    /**
     * @description One event of `killExecSession`.
     */
    public class ExecKillEvent {
        /** @description `signal`, `timeout`, `exited`, `killed`, `error`, or `complete`. */
        public String type;
        /** @description Status message. */
        public String message;
        /** @description Signal name, for `signal`. */
        public String signal;
        /** @description Process ID, for `signal`. */
        public Integer pid;
        /** @description Exit code, for `complete`. */
        public Integer exitCode;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads an event from JSON.
         * @param m The JSON map.
         */
        public ExecKillEvent(Map<String, Object> m) {
            raw = m;
            type = SpritesJson.getString(m, 'type');
            message = SpritesJson.getString(m, 'message');
            signal = SpritesJson.getString(m, 'signal');
            pid = SpritesJson.getInteger(m, 'pid');
            exitCode = SpritesJson.getInteger(m, 'exit_code');
        }
    }
}
