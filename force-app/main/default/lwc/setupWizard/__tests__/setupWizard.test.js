import { createElement } from 'lwc';
import SetupWizard from 'c/setupWizard';
import checkSetupStatus from '@salesforce/apex/ToolingApiService.checkSetupStatus';

jest.mock('@salesforce/apex/ToolingApiService.checkSetupStatus', () => ({ default: jest.fn() }), { virtual: true });

const flush = () => new Promise(process.nextTick);
const ORG = 'https://example.sandbox.my.salesforce.com';

async function render(status) {
    checkSetupStatus.mockResolvedValue({ orgDomainUrl: ORG, ...status });
    const element = createElement('c-setup-wizard', { is: SetupWizard });
    document.body.appendChild(element);
    await flush();
    await flush();
    return element;
}

describe('c-setup-wizard', () => {
    afterEach(() => {
        document.body.replaceChildren();
        jest.clearAllMocks();
    });

    it('starts at step 1 when nothing is set up', async () => {
        const element = await render({ hasNamedCredential: false });
        expect(element.shadowRoot.querySelector('h2').textContent).toContain('Step 1');
    });

    it('shows My Domain endpoints in step 2, not the browser address', async () => {
        const element = await render({ hasNamedCredential: false });
        const next = [...element.shadowRoot.querySelectorAll('lightning-button')].find((b) => b.dataset.step === '2');
        next.click();
        await flush();
        const codes = [...element.shadowRoot.querySelectorAll('code')].map((c) => c.textContent);
        expect(codes).toEqual(expect.arrayContaining([ORG, `${ORG}/services/oauth2/authorize`, `${ORG}/services/oauth2/token`]));
    });

    it('goes to authentication, then checks the server again on request', async () => {
        const element = await render({ hasNamedCredential: true, hasUserAuthenticated: false });
        expect(element.shadowRoot.querySelector('h2').textContent).toContain('Step 3');

        checkSetupStatus.mockResolvedValue({ hasNamedCredential: true, hasUserAuthenticated: true, isConfigured: true });
        [...element.shadowRoot.querySelectorAll('lightning-button')].find((b) => b.label === 'Check Authentication Status').click();
        await flush();
        await flush();
        expect(element.shadowRoot.querySelector('h2').textContent).toContain('Setup Complete');
    });
});
