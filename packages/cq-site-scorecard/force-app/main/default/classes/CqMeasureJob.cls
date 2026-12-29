/**
 * CqMeasureJob: runs the Site Scorecard once a month (Lou, 21 Dec 2026). Scores last month, and in January also sets
 * the new year's targets. Start it once with CqMeasureJob.scheduleMonthly() (2nd of each month, 3 AM).
 */
public with sharing class CqMeasureJob implements Schedulable {
    public static final String JOB_NAME = 'CQ.AI Site Scorecard';

    public void execute(SchedulableContext ctx) { runFor(Date.today()); }

    /**
     * Each year runs as its own background step, so each has its own query limits (about five queries per measure):
     * in January, last year's December and the new year's targets would not fit in one transaction (Lou, 27 Dec 2026).
     * Returns how many steps it queued.
     */
    public static Integer runFor(Date today) {
        Date lastMonth = today.toStartOfMonth().addMonths(-1);
        System.enqueueJob(new YearRun(lastMonth.year(), lastMonth));
        if (today.month() == 1) {   // the new year's targets
            System.enqueueJob(new YearRun(today.year(), lastMonth));
            return 2;
        }
        return 1;
    }

    /** One year: its targets and its months up to the given month. */
    public class YearRun implements Queueable {
        public final Integer year;
        public final Date through;
        public YearRun(Integer year, Date through) { this.year = year; this.through = through; }
        public void execute(QueueableContext ctx) {
            CqMeasureEngine.run(year, through);
            CqSiteScorecard.saveSummary(year);   // the Site records and each measure's course (Lou, 29 Dec 2026)
        }
    }

    public static String scheduleMonthly() {
        return System.schedule(JOB_NAME, '0 0 3 2 * ?', new CqMeasureJob());
    }
}
