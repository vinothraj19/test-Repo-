@isTest
private class ExperienceSiteCreatorTest {

    private class Mock implements HttpCalloutMock {
        Integer status;
        String body;
        String lastEndpoint;
        Mock(Integer status, String body) {
            this.status = status;
            this.body = body;
        }
        public HttpResponse respond(HttpRequest req) {
            lastEndpoint = req.getEndpoint();
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setBody(body);
            return res;
        }
    }

    @isTest
    static void normalizePrefixKeepsLowercaseLettersAndNumbers() {
        System.assertEquals('mysite1', ExperienceSiteCreator.normalizePrefix(' My-Site 1! '));
        System.assertEquals(null, ExperienceSiteCreator.normalizePrefix('   '));
        System.assertEquals(null, ExperienceSiteCreator.normalizePrefix('---'));
        System.assertEquals(null, ExperienceSiteCreator.normalizePrefix(null));
    }

    @isTest
    static void createSiteRequiresAllValues() {
        Test.setMock(HttpCalloutMock.class, new Mock(200, '{}'));
        try {
            ExperienceSiteCreator.createSite('', 'abc', 'Build Your Own (LWR)');
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('required'));
        }
    }

    @isTest
    static void createSiteStartsCreation() {
        Mock mock = new Mock(200, '{}');
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        ExperienceSiteCreator.SiteResult r = ExperienceSiteCreator.createSite(
            'Unit Test Site', 'unittestsitezz9', 'Build Your Own (LWR)');
        Test.stopTest();

        System.assertEquals('unittestsitezz9', r.urlPathPrefix);
        System.assertEquals(false, r.exists);
        System.assert(mock.lastEndpoint.endsWith('/connect/communities'), mock.lastEndpoint);
    }

    @isTest
    static void createSiteShowsTheApiError() {
        Test.setMock(HttpCalloutMock.class, new Mock(400,
            '[{"errorCode":"INVALID_INPUT","message":"The specified template does not exist."}]'));
        try {
            ExperienceSiteCreator.createSite('Bad Site', 'badsitezz9', 'Not A Real Template');
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('The specified template does not exist.'), e.getMessage());
        }
    }

    @isTest
    static void createSiteHandlesAnUnreadableErrorBody() {
        Test.setMock(HttpCalloutMock.class, new Mock(500, 'Server blew up'));
        try {
            ExperienceSiteCreator.createSite('Bad Site', 'badsitezz8', 'Build Your Own (LWR)');
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('500'), e.getMessage());
        }
    }

    @isTest
    static void existingSiteIsReportedInsteadOfCreatedAgain() {
        List<Network> networks = [SELECT UrlPathPrefix FROM Network WHERE UrlPathPrefix != null LIMIT 1];
        if (networks.isEmpty()) {
            return; // no site in this org to test against
        }
        Mock mock = new Mock(200, '{}');
        Test.setMock(HttpCalloutMock.class, mock);

        ExperienceSiteCreator.SiteResult r = ExperienceSiteCreator.createSite(
            'Whatever', networks[0].UrlPathPrefix, 'Build Your Own (LWR)');

        System.assertEquals(true, r.exists);
        System.assertEquals(null, mock.lastEndpoint, 'No create call must be made for an existing site');
    }

    @isTest
    static void getSiteStatusReportsCreatingWhenTheSiteDoesNotExistYet() {
        ExperienceSiteCreator.SiteResult r = ExperienceSiteCreator.getSiteStatus('doesnotexistzz9');
        System.assertEquals('Creating', r.status);
        System.assertEquals('Creating', ExperienceSiteCreator.getSiteStatus(null).status);
    }

    @isTest
    static void getSiteStatusFindsAnExistingSite() {
        List<Network> networks = [SELECT UrlPathPrefix, Status FROM Network WHERE UrlPathPrefix != null LIMIT 1];
        if (networks.isEmpty()) {
            return;
        }
        ExperienceSiteCreator.SiteResult r = ExperienceSiteCreator.getSiteStatus(networks[0].UrlPathPrefix);
        System.assertEquals(networks[0].Status, r.status);
        System.assertNotEquals(null, r.siteUrl);
    }

    @isTest
    static void publishSiteCallsThePublishEndpoint() {
        Mock mock = new Mock(200, '{}');
        Test.setMock(HttpCalloutMock.class, mock);

        ExperienceSiteCreator.SiteResult r = ExperienceSiteCreator.publishSite('0DBXX0000000001', 'unittestsitezz9');

        System.assertEquals('Publish started.', r.message);
        System.assert(mock.lastEndpoint.endsWith('/connect/communities/0DBXX0000000001/publish'), mock.lastEndpoint);
    }

    @isTest
    static void publishSiteRequiresAnId() {
        try {
            ExperienceSiteCreator.publishSite('', 'abc');
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('required'));
        }
    }

    @isTest
    static void publishSiteShowsTheApiError() {
        Test.setMock(HttpCalloutMock.class, new Mock(400,
            '{"errorCode":"INVALID_STATUS","message":"The site is still being created."}'));
        try {
            ExperienceSiteCreator.publishSite('0DBXX0000000001', 'abc');
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('still being created'), e.getMessage());
        }
    }
}
