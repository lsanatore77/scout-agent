/**
 * CqMeasureJob: scores the Site Scorecard every night (Lou, 29 Dec 2026; it ran once a month before). It scores this year
 * through today, the same as the Recalculate button, so new complaints, NCs and audits count the next morning.
 * All through January it also scores last year, so records finished late still count for December.
 * A manager turns it on with Score every night on the Site Scorecard (Lou, 30 Dec 2026: a script cannot reach a packaged
 * class). It runs at 1:05 AM in the time zone of the person who turned it on, as that person, before the dashboard's refresh.
 */
public with sharing class CqMeasureJob implements Schedulable {
    public static final String JOB_NAME = 'CQ.AI Site Scorecard';

    public void execute(SchedulableContext ctx) { runFor(Date.today()); }

    /**
     * Each year runs as its own background step, so each has its own query limits (about five queries per measure):
     * in January, last year and the new year would not fit in one transaction (Lou, 27 Dec 2026).
     * Returns how many steps it queued.
     */
    public static Integer runFor(Date today) {
        Integer steps = 0;
        if (today.month() == 1) {
            System.enqueueJob(new YearRun(today.year() - 1, Date.newInstance(today.year() - 1, 12, 1)));
            steps++;
        }
        System.enqueueJob(new YearRun(today.year(), today));
        return steps + 1;
    }

    /** One year: its targets and its months up to the given date. */
    public class YearRun implements Queueable {
        public final Integer year;
        public final Date through;
        public YearRun(Integer year, Date through) { this.year = year; this.through = through; }
        public void execute(QueueableContext ctx) {
            CqMeasureEngine.run(year, through);
            CqSiteScorecard.saveSummary(year);   // the Site records and each measure's course (Lou, 29 Dec 2026)
        }
    }

    /** When it runs next, or null when it is off. */
    public static Datetime nextRun() {
        for (CronTrigger c : [SELECT NextFireTime FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME AND NextFireTime != null LIMIT 1]) { return c.NextFireTime; }
        return null;
    }

    public static void stopNightly() {
        for (CronTrigger c : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME]) { System.abortJob(c.Id); }
    }

    /** Starts the nightly run, replacing one already scheduled. */
    public static String scheduleNightly() {
        stopNightly();
        return System.schedule(JOB_NAME, '0 5 1 * * ?', new CqMeasureJob());
    }
}
