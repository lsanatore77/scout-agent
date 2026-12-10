/**
 * CqReviewApi: the one place that calls CQ's review API (compliancequest.CQ_Record_Review_API), reached by name from
 * CqDocReviewers (Lou, 3 Dec 2026). It is kept apart and called through System.Callable so no class a Lightning component
 * imports depends on CQ's managed class: saving a component through the Tooling API re-checks everything it depends on, and that
 * check fails inside CQ's package in this save path.
 * Actions: submit (parentId, parentName, contentId, reviewerIds, note, allowedDays), reviewer (reviewerId, note), complete (reviewId, note).
 */
public with sharing class CqReviewApi implements Callable {
    public Object call(String action, Map<String, Object> args) {
        compliancequest.CQ_Record_Review_API api = new compliancequest.CQ_Record_Review_API();
        if (action == 'submit') {
            List<compliancequest.CQ_Record_Reviewer_Param> rl = new List<compliancequest.CQ_Record_Reviewer_Param>();
            Integer days = args.get('allowedDays') == null ? null : Integer.valueOf(args.get('allowedDays'));
            for (Object o : (List<Object>) args.get('reviewerIds')) {
                compliancequest.CQ_Record_Reviewer_Param p = new compliancequest.CQ_Record_Reviewer_Param();
                p.reviewerId = (Id) o; p.allowedDays = days;
                rl.add(p);
            }
            compliancequest.CQ_Record_Review_Param p = new compliancequest.CQ_Record_Review_Param();
            p.activityCode = 'submitforreview'; p.contentId = (String) args.get('contentId'); p.objectType = 'SQX_Controlled_Document';
            p.parentRecordId = (Id) args.get('parentId'); p.parentRecordName = (String) args.get('parentName'); p.reviewType = 'Document Review';
            p.submissionComment = (String) args.get('note'); p.reviewerList = rl;
            api.submitRecordForReview(new List<compliancequest.CQ_Record_Review_Param>{ p });
        } else if (action == 'reviewer') {
            api.completeReviewerTask((String) args.get('reviewerId'), (String) args.get('note'));
        } else if (action == 'complete') {
            api.completeReview((String) args.get('reviewId'), (String) args.get('note'));
        } else {
            throw new CalloutException('Unknown review action ' + action);
        }
        return null;
    }
}
