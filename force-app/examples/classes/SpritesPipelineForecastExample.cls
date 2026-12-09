/**
 * @description End-to-end example. Sends the open pipeline of an account to a sprite. A Python script runs a
 * Monte Carlo forecast there. The result comes back as a JSON file on the account.
 *
 * The simulation is CPU work that is too heavy for Apex limits. The sprite does it, and Salesforce only moves
 * the data.
 *
 * Usage (Anonymous Apex):
 * `Id asyncJobId = SpritesPipelineForecastExample.run(accountId, 200000);`
 * With a worker sprite: call `installWorker('my-worker')` one time, then
 * `SpritesPipelineForecastExample.runOnWorker(accountId, 200000, 'my-worker');`
 */
public with sharing class SpritesPipelineForecastExample {
    /** @description Static resource that holds the Python script. */
    public static final String SCRIPT_RESOURCE = 'SpritesForecastScript';
    /** @description Maximum simulation runs. */
    public static final Integer MAX_SIMULATIONS = 1000000;
    /** @description Maximum value of deals times simulations. The script needs about 1 minute for each 10^9. */
    public static final Long MAX_WORK = 500000000L;
    private static final String CSV_FILE = 'opportunities.csv';
    private static final String SCRIPT_FILE = 'forecast.py';
    private static final String OUTPUT_FILE = 'forecast.json';

    /**
     * @description Starts the forecast job. The job uses a new sprite and a new service, and deletes the sprite at
     * the end.
     * @param accountId The account. The job reads its open opportunities and saves the result on it.
     * @param simulations Simulation runs. 1 to 1000000.
     * @return The ID of the first Queueable job.
     * @throws SpritesException If the simulation count is not valid or too large for the deal count, or the
     * account has no open opportunities.
     */
    public static Id run(Id accountId, Integer simulations) {
        SpritesOffloadSpec spec = newSpec(
                accountId,
                simulations,
                new List<String>{ 'python3', SCRIPT_FILE, CSV_FILE, OUTPUT_FILE, String.valueOf(simulations) }
            )
            .withInput(SCRIPT_FILE, scriptBody());
        return SpritesBackgroundOffloadJob.start(spec);
    }

    /**
     * @description Installs the forecast script as the task `forecast.py` on a worker sprite. Do this one time
     * before `runOnWorker`.
     * @param workerSprite Sprite name. The method creates the sprite if it does not exist.
     * @return `SpritesWorker.INSTALL_STARTED` or `SpritesWorker.INSTALL_RESTARTED`.
     */
    public static String installWorker(String workerSprite) {
        return SpritesWorker.install(workerSprite, new Map<String, Blob>{ SCRIPT_FILE => scriptBody() });
    }

    /**
     * @description Starts the forecast on a worker sprite. The worker already has the script, so the job sends
     * only the CSV file.
     * @param accountId The account. The job reads its open opportunities and saves the result on it.
     * @param simulations Simulation runs. 1 to 1000000.
     * @param workerSprite Name of the worker sprite.
     * @return The ID of the first Queueable job.
     * @throws SpritesException If an argument is not valid, or the account has no open opportunities.
     */
    public static Id runOnWorker(Id accountId, Integer simulations, String workerSprite) {
        SpritesOffloadSpec spec = newSpec(
                accountId,
                simulations,
                new List<String>{ SCRIPT_FILE, CSV_FILE, OUTPUT_FILE, String.valueOf(simulations) }
            )
            .withSprite(workerSprite);
        return SpritesWorkerJob.start(spec);
    }

    private static SpritesOffloadSpec newSpec(Id accountId, Integer simulations, List<String> command) {
        if (simulations == null || simulations < 1 || simulations > MAX_SIMULATIONS) {
            throw new SpritesException('Sprites: simulations must be 1 to ' + MAX_SIMULATIONS + '.');
        }
        List<Opportunity> pipeline = [
            SELECT Name, StageName, Amount, Probability, CloseDate
            FROM Opportunity
            WHERE AccountId = :accountId AND IsClosed = FALSE
            WITH USER_MODE
            ORDER BY CloseDate
            LIMIT 50000
        ];
        if (pipeline.isEmpty()) {
            throw new SpritesException('Sprites: the account has no open opportunities.');
        }
        checkWorkSize(pipeline.size(), simulations);
        String jobId = 'forecast-' + EncodingUtil.convertToHex(Crypto.generateAesKey(128)).left(12);
        return new SpritesOffloadSpec(jobId, command, OUTPUT_FILE, SpritesSaveAsFileHandler.class.getName())
            .withInput(CSV_FILE, Blob.valueOf(toCsv(pipeline)))
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, accountId)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Pipeline forecast')
            .withPolling(1, 30);
    }

    private static Blob scriptBody() {
        return [SELECT Body FROM StaticResource WHERE Name = :SCRIPT_RESOURCE WITH USER_MODE LIMIT 1].Body;
    }

    @TestVisible
    private static void checkWorkSize(Integer deals, Integer simulations) {
        if ((Long) deals * simulations > MAX_WORK) {
            throw new SpritesException(
                'Sprites: deals times simulations must be ' + MAX_WORK + ' or less. Use fewer simulations.'
            );
        }
    }

    @TestVisible
    private static String toCsv(List<Opportunity> pipeline) {
        List<String> lines = new List<String>{ 'name,stage,amount,probability,close_date' };
        for (Opportunity opp : pipeline) {
            lines.add(
                String.join(
                    new List<String>{
                        csvValue(opp.Name),
                        csvValue(opp.StageName),
                        opp.Amount == null ? '' : opp.Amount.setScale(2).toPlainString(),
                        opp.Probability == null ? '' : String.valueOf(opp.Probability.intValue()),
                        opp.CloseDate == null ? '' : String.valueOf(opp.CloseDate)
                    },
                    ','
                )
            );
        }
        return String.join(lines, '\n') + '\n';
    }

    private static String csvValue(String value) {
        if (value == null) {
            return '';
        }
        if (value.containsAny(',"\n\r')) {
            return '"' + value.replace('"', '""') + '"';
        }
        return value;
    }
}
