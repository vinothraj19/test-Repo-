import { LightningElement } from 'lwc';
import createSite from '@salesforce/apex/ExperienceSiteCreator.createSite';
import getSiteStatus from '@salesforce/apex/ExperienceSiteCreator.getSiteStatus';
import publishSite from '@salesforce/apex/ExperienceSiteCreator.publishSite';

const POLL_MS = 15000;          // check the site every 15 seconds
const MAX_MINUTES = 25;         // give up after 25 minutes
const MAX_PUBLISH_ATTEMPTS = 12;

// Stages of the button's work
const IDLE = 0;
const CREATING = 1;             // asking Salesforce to create the site
const WAITING = 2;              // site is being built by Salesforce
const PUBLISHING = 3;           // publish requested, waiting for "Live"
const LIVE = 4;

export default class ExperienceSiteCreator extends LightningElement {
    siteName = '';
    urlPath = '';
    templateName = 'Build Your Own (LWR)';
    stage = IDLE;
    errorMessage = '';
    siteUrl = '';
    infoMessage = '';

    urlPathEdited = false;
    timer;
    startedAt;
    publishAttempts = 0;
    publishRequested = false;
    siteId;

    templateOptions = [
        { label: 'Build Your Own (LWR)', value: 'Build Your Own (LWR)' },
        { label: 'Build Your Own', value: 'Build Your Own' },
        { label: 'Customer Service', value: 'Customer Service' },
        { label: 'Customer Account Portal', value: 'Customer Account Portal' },
        { label: 'Help Center', value: 'Help Center' },
        { label: 'Partner Central', value: 'Partner Central' },
        { label: 'Partner Central (Enhanced)', value: 'Partner Central (Enhanced)' },
        { label: 'Microsite (LWR)', value: 'Microsite (LWR)' },
        { label: 'Aloha', value: 'Aloha' },
        { label: 'Lightning Out (LWR)', value: 'Lightning Out (LWR)' },
        { label: 'Salesforce Tabs + Visualforce', value: 'Salesforce Tabs + Visualforce' }
    ];

    // ---------- getters used by the template ----------
    get busy() {
        // Disabled only while work is running; after an error the user can try again.
        return !this.errorMessage && this.stage !== IDLE && this.stage !== LIVE;
    }
    get showProgress() {
        return this.stage !== IDLE;
    }
    get isLive() {
        return this.stage === LIVE;
    }
    get hasError() {
        return !!this.errorMessage;
    }
    get steps() {
        const defs = [
            { key: 'create', label: 'Create the site', at: CREATING },
            { key: 'wait', label: 'Wait until Salesforce finishes building it', at: WAITING },
            { key: 'publish', label: 'Publish the site', at: PUBLISHING }
        ];
        return defs.map((d) => {
            let icon = 'utility:record';
            let css = 'slds-text-color_weak';
            if (this.stage > d.at || this.stage === LIVE) {
                icon = 'utility:success';
                css = 'slds-text-color_success';
            } else if (this.stage === d.at) {
                icon = this.hasError ? 'utility:error' : 'utility:clock';
                css = this.hasError ? 'slds-text-color_error' : '';
            }
            return { ...d, icon, css: 'slds-item_label slds-m-left_x-small ' + css };
        });
    }

    // ---------- inputs ----------
    handleName(event) {
        this.siteName = event.target.value;
        if (!this.urlPathEdited) {
            this.urlPath = this.toPrefix(this.siteName);
        }
    }
    handlePath(event) {
        this.urlPathEdited = true;
        this.urlPath = this.toPrefix(event.target.value);
    }
    handleTemplate(event) {
        this.templateName = event.detail.value;
    }
    toPrefix(value) {
        return (value || '').toLowerCase().replace(/[^a-z0-9]/g, '');
    }

    // ---------- the button ----------
    async handleCreate() {
        this.errorMessage = '';
        this.infoMessage = '';
        this.siteUrl = '';
        if (!this.siteName.trim() || !this.urlPath || !this.templateName) {
            this.errorMessage = 'Please enter the site name, a URL path and pick a template.';
            return;
        }

        this.clearTimer();
        this.startedAt = Date.now();
        this.publishAttempts = 0;
        this.publishRequested = false;
        this.siteId = undefined;
        this.stage = CREATING;

        try {
            const result = await createSite({
                siteName: this.siteName.trim(),
                urlPathPrefix: this.urlPath,
                templateName: this.templateName
            });
            if (result.exists) {
                this.infoMessage = result.message;
            }
            this.handleStatus(result);
        } catch (error) {
            this.fail(error);
        }
    }

    // Look at the site and decide the next step
    handleStatus(site) {
        if (site && site.id) {
            this.siteId = site.id;
            this.siteUrl = site.siteUrl || this.siteUrl;
            if (site.status === 'Live') {
                this.stage = LIVE;
                this.clearTimer();
                return;
            }
            // The site exists but is not live: publish it (once, with retries on errors)
            this.stage = this.publishRequested ? PUBLISHING : WAITING;
            this.tryPublish();
            return;
        }
        this.stage = WAITING;
        this.scheduleNextCheck();
    }

    async tryPublish() {
        if (!this.publishRequested) {
            try {
                await publishSite({ networkId: this.siteId, urlPathPrefix: this.urlPath });
                this.publishRequested = true;
                this.stage = PUBLISHING;
            } catch (error) {
                // Usually "still being created": try again on the next check.
                this.publishAttempts += 1;
                if (this.publishAttempts >= MAX_PUBLISH_ATTEMPTS) {
                    this.fail(error);
                    return;
                }
            }
        }
        this.scheduleNextCheck();
    }

    scheduleNextCheck() {
        if (Date.now() - this.startedAt > MAX_MINUTES * 60 * 1000) {
            this.fail({ body: { message: 'The site is taking too long. Check Setup > Digital Experiences > All Sites.' } });
            return;
        }
        this.clearTimer();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.timer = setTimeout(() => this.checkSite(), POLL_MS);
    }

    async checkSite() {
        try {
            const site = await getSiteStatus({ urlPathPrefix: this.urlPath });
            this.handleStatus(site);
        } catch (error) {
            this.fail(error);
        }
    }

    fail(error) {
        this.clearTimer();
        // The stage that failed stays visible, and the button is enabled again.
        this.errorMessage =
            (error && error.body && error.body.message) || (error && error.message) || 'Something went wrong.';
    }

    clearTimer() {
        if (this.timer) {
            clearTimeout(this.timer);
            this.timer = undefined;
        }
    }

    disconnectedCallback() {
        this.clearTimer();
    }
}
