/**
 * @description Settings of one offload job: the files to upload, the command to run, the output file,
 * and the handler that gets the result. The jobs keep this object between Queueable steps.
 */
public with sharing class SpritesOffloadSpec {
    /** @description Root folder of the job folders on the sprite. */
    public static final String WORK_ROOT = '/tmp/salesforce-jobs';
    /** @description Maximum Queueable delay in minutes. */
    public static final Integer MAX_POLL_MINUTES = 10;
    /** @description Runner script that a background job writes to the job folder. */
    public static final String RUNNER_FILE = '.sprites-runner.sh';
    /** @description Marker file. The runner writes it when the command ends. */
    public static final String DONE_FILE = '.done';
    /** @description File with the exit code of the command. */
    public static final String EXIT_CODE_FILE = '.exit_code';
    /** @description File with the standard output of a background command. */
    public static final String STDOUT_FILE = '.stdout.log';
    /** @description File with the standard error of a background command. */
    public static final String STDERR_FILE = '.stderr.log';
    /** @description Job folder names that the jobs use. Input and output files cannot use them. */
    public static final Set<String> RESERVED_FILES = new Set<String>{
        RUNNER_FILE,
        DONE_FILE,
        EXIT_CODE_FILE,
        STDOUT_FILE,
        STDERR_FILE
    };
    private static final Pattern JOB_ID = Pattern.compile('^[a-z0-9][a-z0-9-]{0,39}$');

    /** @description Unique job ID: lowercase letters, digits, and hyphens. 1 to 40 characters. */
    public String jobId { get; private set; }
    /** @description Command and arguments. The command runs in the job folder. */
    public List<String> command { get; private set; }
    /** @description Output file, relative to the job folder. */
    public String outputFile { get; private set; }
    /** @description Name of a class that implements SpritesOffloadHandler. */
    public String handlerClass { get; private set; }
    /** @description Files to upload, by path relative to the job folder. */
    public Map<String, Blob> inputFiles { get; private set; }
    /** @description Your values for the handler, for example a record ID. */
    public Map<String, String> context { get; private set; }
    /** @description True to delete the sprite at the end. False to keep it and delete only the job folder. */
    public Boolean deleteSprite { get; private set; }
    /** @description Minutes between two status checks of a background job. 1 to 10. */
    public Integer pollMinutes { get; private set; }
    /** @description Maximum status checks of a background job. */
    public Integer maxPolls { get; private set; }
    /** @description Folder that holds the job folders. Default: `WORK_ROOT`. */
    public String workRoot { get; private set; }
    private String spriteName;

    /**
     * @description Makes the settings. By default the job uses a new sprite `sf-<jobId>` and deletes it at the end.
     * @param jobId Unique job ID.
     * @param command Command and arguments.
     * @param outputFile Output file, relative to the job folder.
     * @param handlerClass Name of the handler class.
     */
    public SpritesOffloadSpec(String jobId, List<String> command, String outputFile, String handlerClass) {
        this.jobId = jobId;
        this.command = command;
        this.outputFile = outputFile;
        this.handlerClass = handlerClass;
        this.inputFiles = new Map<String, Blob>();
        this.context = new Map<String, String>();
        this.deleteSprite = true;
        this.pollMinutes = 1;
        this.maxPolls = 30;
        this.workRoot = WORK_ROOT;
    }

    /**
     * @description Uses a sprite that you name. The job creates the sprite if it does not exist. The job does not
     * delete this sprite. At the end, it stops the service and deletes only the job folder.
     * @param name Sprite name.
     * @return This spec.
     */
    public SpritesOffloadSpec withSprite(String name) {
        this.spriteName = name;
        this.deleteSprite = false;
        return this;
    }

    /**
     * @description Keeps the job sprite `sf-<jobId>` at the end. The job deletes only the job folder.
     * @return This spec.
     */
    public SpritesOffloadSpec keepSprite() {
        this.deleteSprite = false;
        return this;
    }

    /**
     * @description Adds a file to upload.
     * @param path Path relative to the job folder.
     * @param content File bytes.
     * @return This spec.
     */
    public SpritesOffloadSpec withInput(String path, Blob content) {
        inputFiles.put(path, content);
        return this;
    }

    /**
     * @description Adds a value for the handler.
     * @param key Key.
     * @param value Value.
     * @return This spec.
     */
    public SpritesOffloadSpec withContext(String key, String value) {
        context.put(key, value);
        return this;
    }

    /**
     * @description Sets the status checks of a background job.
     * @param pollMinutes Minutes between two checks. 1 to 10.
     * @param maxPolls Maximum checks. The job fails after the last check.
     * @return This spec.
     */
    public SpritesOffloadSpec withPolling(Integer pollMinutes, Integer maxPolls) {
        this.pollMinutes = pollMinutes;
        this.maxPolls = maxPolls;
        return this;
    }

    /**
     * @description Sets the folder that holds the job folders. SpritesWorkerJob uses the job folder of the worker.
     * @param root Absolute path, with no trailing `/`.
     * @return This spec.
     */
    public SpritesOffloadSpec withWorkRoot(String root) {
        this.workRoot = root;
        return this;
    }

    /** @description Gives the sprite name. @return The name. */
    public String getSpriteName() {
        return spriteName == null ? 'sf-' + jobId : spriteName;
    }

    /** @description Gives the service name of a background job. @return The name. */
    public String getServiceName() {
        return 'sf-' + jobId;
    }

    /** @description Gives the job folder on the sprite. @return The absolute path. */
    public String getWorkDir() {
        return workRoot + '/' + jobId;
    }

    /**
     * @description Gives the absolute path of a file in the job folder.
     * @param relativePath Path relative to the job folder.
     * @return The absolute path.
     */
    public String getWorkPath(String relativePath) {
        return getWorkDir() + '/' + relativePath;
    }

    /**
     * @description Gives the settings as a map for JSON, for example to save them in a record. The map does not
     * hold the input files.
     * @return The map.
     */
    public Map<String, Object> toMap() {
        return new Map<String, Object>{
            'jobId' => jobId,
            'command' => command,
            'outputFile' => outputFile,
            'handlerClass' => handlerClass,
            'context' => context,
            'deleteSprite' => deleteSprite,
            'pollMinutes' => pollMinutes,
            'maxPolls' => maxPolls,
            'workRoot' => workRoot,
            'spriteName' => spriteName
        };
    }

    /**
     * @description Makes the settings from a map of `toMap`, after JSON. The input files are empty.
     * @param data The map.
     * @return The settings.
     * @throws SpritesException If the map is not a spec map.
     */
    public static SpritesOffloadSpec fromMap(Map<String, Object> data) {
        if (data == null) {
            throw new SpritesException('Sprites: the spec map is null.');
        }
        if (!(data.get('command') instanceof List<Object>)) {
            throw new SpritesException('Sprites: the spec map must have a command list.');
        }
        try {
            List<String> command = new List<String>();
            for (Object item : (List<Object>) data.get('command')) {
                command.add((String) item);
            }
            SpritesOffloadSpec spec = new SpritesOffloadSpec(
                (String) data.get('jobId'),
                command,
                (String) data.get('outputFile'),
                (String) data.get('handlerClass')
            );
            Map<String, Object> context = (Map<String, Object>) data.get('context');
            for (String key : context == null ? new Set<String>() : context.keySet()) {
                spec.context.put(key, (String) context.get(key));
            }
            spec.spriteName = (String) data.get('spriteName');
            // A missing value must not delete a sprite.
            spec.deleteSprite = (Boolean) data.get('deleteSprite') == true;
            if (data.get('pollMinutes') != null) {
                spec.pollMinutes = (Integer) data.get('pollMinutes');
            }
            if (data.get('maxPolls') != null) {
                spec.maxPolls = (Integer) data.get('maxPolls');
            }
            if (data.get('workRoot') != null) {
                spec.workRoot = (String) data.get('workRoot');
            }
            return spec;
        } catch (TypeException e) {
            throw new SpritesException('Sprites: the spec map has a value of the wrong type.', e);
        }
    }

    /**
     * @description Checks the settings. Call it before the first callout.
     * @throws SpritesException If a setting is not valid.
     */
    public void validate() {
        if (jobId == null || !JOB_ID.matcher(jobId).matches()) {
            throw new SpritesException(
                'Sprites: jobId must have 1 to 40 lowercase letters, digits, or hyphens, and start with a letter or digit.'
            );
        }
        if (String.isBlank(getSpriteName())) {
            throw new SpritesException('Sprites: spriteName is required.');
        }
        if (
            String.isBlank(workRoot) ||
            !workRoot.startsWith('/') ||
            workRoot.endsWith('/') ||
            !isRelativePath(workRoot.substring(1))
        ) {
            throw new SpritesException('Sprites: workRoot must be an absolute path with no ".." and no trailing "/".');
        }
        if (command == null || command.isEmpty()) {
            throw new SpritesException('Sprites: command is required.');
        }
        if (!isRelativePath(outputFile)) {
            throw new SpritesException('Sprites: outputFile must be a relative path inside the job folder.');
        }
        checkNotReserved(outputFile);
        for (String path : inputFiles.keySet()) {
            if (!isRelativePath(path)) {
                throw new SpritesException(
                    'Sprites: input path "' + path + '" must be a relative path inside the job folder.'
                );
            }
            checkNotReserved(path);
        }
        if (pollMinutes == null || pollMinutes < 1 || pollMinutes > MAX_POLL_MINUTES) {
            throw new SpritesException('Sprites: pollMinutes must be 1 to ' + MAX_POLL_MINUTES + '.');
        }
        if (maxPolls == null || maxPolls < 1) {
            throw new SpritesException('Sprites: maxPolls must be 1 or more.');
        }
        newHandler();
    }

    /**
     * @description Makes the handler.
     * @return The handler.
     * @throws SpritesException If the class does not exist or does not implement SpritesOffloadHandler.
     */
    public SpritesOffloadHandler newHandler() {
        Type handlerType = String.isBlank(handlerClass) ? null : Type.forName(handlerClass);
        if (handlerType == null) {
            throw new SpritesException('Sprites: handlerClass "' + handlerClass + '" does not exist.');
        }
        Object handler;
        try {
            handler = handlerType.newInstance();
        } catch (TypeException e) {
            throw new SpritesException('Sprites: handlerClass needs a public no-argument constructor.', e);
        }
        if (!(handler instanceof SpritesOffloadHandler)) {
            throw new SpritesException('Sprites: handlerClass must implement SpritesOffloadHandler.');
        }
        return (SpritesOffloadHandler) handler;
    }

    private static void checkNotReserved(String path) {
        if (RESERVED_FILES.contains(path)) {
            throw new SpritesException('Sprites: the file name "' + path + '" is reserved for the job.');
        }
    }

    private static Boolean isRelativePath(String path) {
        if (String.isBlank(path) || path.startsWith('/')) {
            return false;
        }
        for (String segment : path.split('/')) {
            if (segment == '..') {
                return false;
            }
        }
        return true;
    }
}
