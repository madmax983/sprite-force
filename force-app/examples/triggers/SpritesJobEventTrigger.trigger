/**
 * @description Takes the job events from the worker sprites. All logic is in SpritesJobEvents.
 */
trigger SpritesJobEventTrigger on Sprites_Job_Event__e(after insert) {
    SpritesJobEvents.handle(Trigger.new);
}
