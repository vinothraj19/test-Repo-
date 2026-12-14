/**
 * Creates and publishes an Experience Cloud (Digital Experiences) site from a button.
 *
 * Apex has no built-in method to create or publish a site, so this class calls the
 * org's own Connect REST API:
 *   POST /services/data/vXX.0/connect/communities                    (create)
 *   POST /services/data/vXX.0/connect/communities/{id}/publish       (publish)
 *
 * Site creation is asynchronous (it takes a few minutes), so the Lightning component
 * calls createSite() first, then polls getSiteStatus(), and calls publishSite() as soon
 * as the site exists.
 *
 * Authentication: the REST call needs an API-capable session id. Apex running for a
 * Lightning component does not get one from UserInfo.getSessionId(), so the id is read
 * from the ExperienceSessionId Visualforce page. (For production, use a Named Credential.)
 */
public with sharing class ExperienceSiteCreator {

    private static final String API_VERSION = 'v68.0';

    public class SiteResult {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
        @AuraEnabled public String urlPathPrefix;
        @AuraEnabled public String status;      // Live / UnderConstruction / DownForMaintenance / Creating
        @AuraEnabled public String siteUrl;
        @AuraEnabled public String message;
        @AuraEnabled public Boolean exists = false;
    }

    // ------------------------------------------------------------------
    // Step 1: create the site (or report that it already exists)
    // ------------------------------------------------------------------
    @AuraEnabled
    public static SiteResult createSite(String siteName, String urlPathPrefix, String templateName) {
        try {
            String name = String.isBlank(siteName) ? null : siteName.trim();
            String prefix = normalizePrefix(urlPathPrefix);
            String template = String.isBlank(templateName) ? null : templateName.trim();

            if (name == null || prefix == null || template == null) {
                throw failure('Site name, URL path and template are all required.');
            }

            // Same URL path already used: do not create a second site, just report it.
            SiteResult existing = findSite(prefix);
            if (existing != null) {
                existing.exists = true;
                existing.message = 'A site with the URL path "' + prefix + '" already exists.';
                return existing;
            }

            Map<String, Object> body = new Map<String, Object>{
                'name' => name,
                'urlPathPrefix' => prefix,
                'templateName' => template,
                'description' => 'Created from the Home page button'
            };
            HttpResponse res = callRest('POST', '/connect/communities', JSON.serialize(body));
            if (res.getStatusCode() < 200 || res.getStatusCode() > 299) {
                throw failure('Create failed (' + res.getStatusCode() + '): ' + errorMessage(res));
            }

            SiteResult result = new SiteResult();
            result.name = name;
            result.urlPathPrefix = prefix;
            result.status = 'Creating';
            result.message = 'Site creation started. It takes a few minutes.';
            SiteResult created = findSite(prefix);
            if (created != null) {
                return created;
            }
            return result;
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw failure('Could not create the site: ' + e.getMessage());
        }
    }

    // ------------------------------------------------------------------
    // Step 2: poll until the site exists
    // ------------------------------------------------------------------
    @AuraEnabled
    public static SiteResult getSiteStatus(String urlPathPrefix) {
        try {
            String prefix = normalizePrefix(urlPathPrefix);
            SiteResult found = prefix == null ? null : findSite(prefix);
            if (found != null) {
                return found;
            }
            SiteResult pending = new SiteResult();
            pending.urlPathPrefix = prefix;
            pending.status = 'Creating';
            pending.message = 'Waiting for Salesforce to finish creating the site.';
            return pending;
        } catch (Exception e) {
            throw failure('Could not read the site status: ' + e.getMessage());
        }
    }

    // ------------------------------------------------------------------
    // Step 3: publish the site
    // ------------------------------------------------------------------
    @AuraEnabled
    public static SiteResult publishSite(String networkId, String urlPathPrefix) {
        try {
            if (String.isBlank(networkId)) {
                throw failure('The site id is required to publish.');
            }
            HttpResponse res = callRest('POST', '/connect/communities/' + networkId + '/publish', '{}');
            if (res.getStatusCode() < 200 || res.getStatusCode() > 299) {
                throw failure('Publish failed (' + res.getStatusCode() + '): ' + errorMessage(res));
            }
            SiteResult result = String.isBlank(urlPathPrefix) ? null : findSite(normalizePrefix(urlPathPrefix));
            if (result == null) {
                result = new SiteResult();
                result.id = networkId;
            }
            result.message = 'Publish started.';
            return result;
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw failure('Could not publish the site: ' + e.getMessage());
        }
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    // AuraHandledException only returns its text from getMessage() when setMessage() is called.
    private static AuraHandledException failure(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
    // Lower case letters and numbers only, as Salesforce requires for the URL path.
    @TestVisible
    private static String normalizePrefix(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        String cleaned = value.trim().toLowerCase().replaceAll('[^a-z0-9]', '');
        return String.isBlank(cleaned) ? null : cleaned;
    }

    private static SiteResult findSite(String prefix) {
        List<Network> networks = [
            SELECT Id, Name, UrlPathPrefix, Status
            FROM Network
            WHERE UrlPathPrefix = :prefix
            LIMIT 1
        ];
        if (networks.isEmpty()) {
            return null;
        }
        Network n = networks[0];
        SiteResult r = new SiteResult();
        r.id = n.Id;
        r.name = n.Name;
        r.urlPathPrefix = n.UrlPathPrefix;
        r.status = n.Status;
        r.siteUrl = siteUrl(n.UrlPathPrefix);
        return r;
    }

    private static String siteUrl(String prefix) {
        // https://<my domain>.my.site.com/<prefix> is built from the org's My Domain.
        String host = URL.getOrgDomainUrl().getHost();
        String siteHost = host.replace('.my.salesforce.com', '.my.site.com');
        return 'https://' + siteHost + '/' + prefix;
    }

    private static HttpResponse callRest(String method, String path, String body) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm() + '/services/data/' + API_VERSION + path);
        req.setMethod(method);
        req.setHeader('Authorization', 'Bearer ' + apiSessionId());
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(120000);
        if (body != null) {
            req.setBody(body);
        }
        return new Http().send(req);
    }

    @TestVisible
    private static String apiSessionId() {
        if (Test.isRunningTest()) {
            return 'test-session-id';
        }
        String content = Page.ExperienceSessionId.getContent().toString();
        String sessionId = content.substringBetween('SESSION_START', 'SESSION_END');
        if (String.isBlank(sessionId)) {
            throw failure('Could not get an API session. Check that your profile can use the ExperienceSessionId page and API.');
        }
        return sessionId;
    }

    private static String errorMessage(HttpResponse res) {
        String raw = res.getBody();
        try {
            Object parsed = JSON.deserializeUntyped(raw);
            if (parsed instanceof List<Object>) {
                List<Object> items = (List<Object>) parsed;
                if (!items.isEmpty() && items[0] instanceof Map<String, Object>) {
                    Object message = ((Map<String, Object>) items[0]).get('message');
                    if (message != null) {
                        return String.valueOf(message);
                    }
                }
            } else if (parsed instanceof Map<String, Object>) {
                Object message = ((Map<String, Object>) parsed).get('message');
                if (message != null) {
                    return String.valueOf(message);
                }
            }
        } catch (Exception ignore) {
            // fall through to the raw body
        }
        return String.isBlank(raw) ? res.getStatus() : raw;
    }
}
