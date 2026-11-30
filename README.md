# JobConnect API

[![CI](https://github.com/sudhan-murugan/jobconnect-backend/actions/workflows/ci.yml/badge.svg)](https://github.com/sudhan-murugan/jobconnect-backend/actions/workflows/ci.yml)

REST API for **JobConnect**, a job portal where recruiters post jobs and job seekers search, apply with a PDF resume and track their applications.

| | |
| --- | --- |
| **Live API** | https://jobconnect-api-st5u.onrender.com |
| **Interactive docs (Swagger)** | https://jobconnect-api-st5u.onrender.com/api/docs |
| **Live website** | https://jobconnect-cvu9.onrender.com |
| **Frontend repo** | [jobconnect-frontend](https://github.com/sudhan-murugan/jobconnect-frontend) |

**Demo logins** (password `Demo1234`): `demo.recruiter@example.com` (recruiter) and `demo.seeker@example.com` (job seeker).
Hosted on free tiers: after 15 idle minutes the first request takes up to a minute while the server wakes up.

## Features

- **Accounts and roles:** register as a job seeker or recruiter; JWT authentication; bcrypt password hashing; role-based access control (`401` vs `403` returned correctly).
- **Jobs:** recruiters post, edit and delete their own jobs; anyone can search by keyword (weighted full-text search), filter by location and job type, and page through results.
- **Applications:** job seekers apply with a PDF resume (or their saved profile resume) and a cover note; one application per job, enforced by the database; recruiters review applicants and set the status (applied, shortlisted, rejected).
- **Private file storage:** resumes are stored in MongoDB GridFS and only served to the applicant and the job's recruiter.
- **Profiles:** editable profile (headline, skills, location) and a saved resume.
- **Quality:** input validation on every write, central error handling, 108 automated tests (~98% coverage), OpenAPI/Swagger docs, Docker image, CI on every push.

## Architecture

```mermaid
flowchart LR
    U(["Browser"])
    subgraph Render["Render (free tier)"]
        FE["Frontend<br/>React SPA, static site on a CDN"]
        BE["Backend API<br/>Express 5 in Docker"]
    end
    subgraph Atlas["MongoDB Atlas"]
        DB[("Database<br/>users, jobs, applications")]
        FS[("GridFS<br/>resume PDFs")]
    end
    U -- "1. downloads HTML, JS, CSS" --> FE
    U -- "2. JSON over HTTPS<br/>Authorization: Bearer JWT" --> BE
    BE -- "Mongoose" --> DB
    BE -- "file streams" --> FS
```

**How the pieces fit together**

- **Frontend ↔ backend:** the React app is plain static files. Once loaded, the browser calls this API directly over HTTPS with JSON (there is no server in between). Because the two live on different domains, the API only accepts browser requests from the origin(s) in `CORS_ORIGIN`.
- **Authentication:** after login, the browser sends the JWT in the `Authorization` header on every request. The API is **stateless**: it keeps no sessions, verifies the token's signature on each request, and reloads the user from the database so a deleted account or changed role takes effect immediately.
- **Backend ↔ database:** the API uses Mongoose models (with schema validation and indexes) for users, jobs and applications, and GridFS (MongoDB's file storage) for resume PDFs. Nothing is stored on the server's disk, so the API container can be restarted or redeployed at any time.
- **The frontend never talks to the database.** Every rule (who may edit a job, who may download a resume) is enforced in the API.

### Login and an authenticated request

```mermaid
sequenceDiagram
    autonumber
    participant B as Browser (React)
    participant A as API (Express)
    participant D as MongoDB
    B->>A: POST /api/auth/login {email, password}
    A->>D: find user by email
    A->>A: bcrypt.compare(password, hash)
    A-->>B: 200 {token, user}
    Note over B: token saved in localStorage,<br/>user kept in AuthContext
    B->>A: GET /api/applications/me<br/>Authorization: Bearer token
    A->>A: verify JWT signature and expiry
    A->>D: load user (fresh role), then applications
    A-->>B: 200 {applications, counts}
```

### Request pipeline

Each route lists its middleware in order; any step can stop the request by throwing an error, which the central error handler turns into a JSON response.

```mermaid
flowchart TB
    R["HTTP request"] --> G["Global middleware<br/>helmet · cors · express.json · morgan"]
    G --> RT["Router<br/>/api/auth · /api/jobs · /api/applications · /api/users"]
    RT --> AU["authenticate<br/>verify JWT, load req.user (401)"]
    AU --> RO["authorize(role)<br/>wrong role (403)"]
    RO --> UP["uploadResume (Multer)<br/>PDF only, 5 MB (400 / 413)"]
    UP --> VA["validate(rules)<br/>express-validator (400)"]
    VA --> C["Controller<br/>business rules, ownership (403 / 404 / 409)"]
    C --> M["Mongoose models + GridFS"]
    C --> OK["JSON response"]
    AU -. "throw ApiError" .-> E["Error handler<br/>{ message, details }"]
    RO -.-> E
    UP -.-> E
    VA -.-> E
    C -.-> E
```

Not every route uses every step: public routes skip `authenticate`, and only uploads use Multer.

### Data model

```mermaid
erDiagram
    USER ||--o{ JOB : "posts (recruiter)"
    USER ||--o{ APPLICATION : "submits (job seeker)"
    JOB ||--o{ APPLICATION : "receives"
    USER {
        string name
        string email "unique"
        string passwordHash "bcrypt, never returned"
        string role "job_seeker or recruiter"
        string headline
        string_array skills
        string location
        object resume "profile PDF in GridFS"
    }
    JOB {
        string title "text index"
        string description "text index"
        string company
        string location
        string jobType "full-time, part-time, remote"
        object salaryRange "min, max, currency"
        string_array skills
        ObjectId postedBy "ref USER"
    }
    APPLICATION {
        ObjectId job "ref JOB"
        ObjectId applicant "ref USER"
        object resume "own copy in GridFS"
        string coverNote
        string status "applied, shortlisted, rejected"
    }
```

- **Applications:** a unique compound index on `{ job, applicant }` allows one application per job seeker per job.
- **Jobs:** a weighted text index (title > skills > company > description) powers keyword search, and indexes on `createdAt`, `jobType` and `postedBy` keep listings fast.
- **Timestamps:** every document has `createdAt` and `updatedAt`.

## Tech stack

| Area | Technology |
| --- | --- |
| Runtime and framework | Node.js 22+ (24 in production), Express 5 |
| Database | MongoDB Atlas with Mongoose; GridFS for files |
| Auth | JWT (jsonwebtoken), bcrypt, role-based access control |
| Validation | express-validator |
| Uploads | Multer (memory storage, PDF checks) |
| Security | Helmet headers, CORS allow-list, rate limiting on login/register |
| API docs | OpenAPI 3 + Swagger UI |
| Testing | Jest, Supertest, mongodb-memory-server |
| Delivery | Docker, Render (Blueprint), GitHub Actions CI |

## Getting started

### Prerequisites

- Node.js 22 or newer
- MongoDB running locally, or a MongoDB Atlas connection string

### Setup

```bash
git clone https://github.com/sudhan-murugan/jobconnect-backend.git
cd jobconnect-backend
npm install
cp .env.example .env   # then set JWT_SECRET (see below)
npm run seed           # optional: demo accounts, sample jobs and applications
npm run dev            # http://localhost:5000, restarts on file changes
```

Then open the interactive API docs at **http://localhost:5000/api/docs**. The frontend is set up separately; see the [frontend README](https://github.com/sudhan-murugan/jobconnect-frontend).

### Scripts

| Script | What it does |
| --- | --- |
| `npm run dev` | Start with auto-restart on changes (`node --watch`) |
| `npm start` | Start for production |
| `npm run seed` | Create demo accounts, jobs and applications (safe to re-run) |
| `npm test` | Run the test suite (no database setup needed) |
| `npm run test:coverage` | Tests plus a coverage report (fails below the thresholds) |
| `npm run test:watch` | Re-run tests on file changes |

### Demo data

`npm run seed` creates the accounts below (password `Demo1234`), 12 sample jobs at fictional companies, and 7 applications with generated PDF resumes in different statuses. The first two job seekers also have a resume saved on their profile; the third has none, to try the upload flow. Re-running it resets only this demo data.

| Role | Email |
| --- | --- |
| Recruiter | `demo.recruiter@example.com` |
| Job seeker | `demo.seeker@example.com` |
| Job seeker | `demo.seeker2@example.com` |
| Job seeker | `demo.seeker3@example.com` |

## Environment variables

| Variable | Required | Default | Description |
| --- | --- | --- | --- |
| `NODE_ENV` | no | `development` | `development`, `production` or `test` |
| `PORT` | no | `5000` | Port the API listens on |
| `MONGODB_URI` | **yes** | none | MongoDB connection string |
| `CORS_ORIGIN` | no | `http://localhost:5173` | Allowed frontend origin(s), comma-separated |
| `JWT_SECRET` | **yes** | none | Secret for signing login tokens (32+ characters in production) |
| `JWT_EXPIRES_IN` | no | `1d` | Token lifetime, e.g. `15m`, `1d`, `7d` |
| `BCRYPT_SALT_ROUNDS` | no | `12` | bcrypt cost factor for password hashing |

The server refuses to start if a required variable is missing. Generate a JWT secret with:

```bash
node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"
```

## API

Full, interactive documentation: **`GET /api/docs`** (Swagger UI; log in, click **Authorize**, paste the token). Raw OpenAPI spec: `GET /api/docs.json`.

| Method | Path | Access | Description |
| --- | --- | --- | --- |
| GET | `/health` | Public | Health check |
| POST | `/api/auth/register` | Public | Create an account (`job_seeker` or `recruiter`), returns `{ token, user }` |
| POST | `/api/auth/login` | Public | Log in, returns `{ token, user }` |
| GET | `/api/auth/me` | Logged in | The current user |
| GET | `/api/jobs` | Public | List and search jobs (see below) |
| GET | `/api/jobs/:id` | Public | One job |
| POST | `/api/jobs` | Recruiter | Post a job |
| GET | `/api/jobs/mine` | Recruiter | Your own jobs, with applicant counts per status |
| PUT | `/api/jobs/:id` | Recruiter, owner | Replace a job (full update) |
| DELETE | `/api/jobs/:id` | Recruiter, owner | Delete a job and its applications |
| POST | `/api/jobs/:id/apply` | Job seeker | Apply: `multipart/form-data` with `resume` (PDF, max 5 MB) or `useProfileResume=true`, plus optional `coverNote` |
| GET | `/api/jobs/:id/applications` | Recruiter, owner | The job's applicants, with counts per status |
| GET | `/api/applications/me` | Job seeker | Your applications (`?job=<id>` to check one job) |
| PATCH | `/api/applications/:id/status` | Recruiter, job owner | Set status: `applied`, `shortlisted` or `rejected` |
| GET | `/api/applications/:id/resume` | Applicant or job owner | Download the submitted resume (PDF) |
| PUT | `/api/users/me` | Logged in | Update your profile: `name`, `headline`, `location`, `skills` |
| POST | `/api/users/me/resume` | Job seeker | Upload or replace your profile resume (PDF, max 5 MB) |
| GET | `/api/users/me/resume` | Job seeker | Download your profile resume |
| DELETE | `/api/users/me/resume` | Job seeker | Remove your profile resume |

### Searching jobs

`GET /api/jobs` returns `{ jobs, pagination: { page, limit, total, totalPages } }`. All query parameters are optional and can be combined:

| Parameter | Example | Behaviour |
| --- | --- | --- |
| `keyword` | `react` | Full-text search over title, skills, company and description; results sorted by relevance |
| `location` | `singapore` | Case-insensitive partial match (input is escaped, so it's never treated as a regex) |
| `jobType` | `remote` | `full-time`, `part-time` or `remote` |
| `postedBy` | a user id | Only jobs posted by that recruiter |
| `page` | `2` | Page number (default 1) |
| `limit` | `20` | Jobs per page (default 10, max 50) |

```bash
curl "https://jobconnect-api-st5u.onrender.com/api/jobs?keyword=react&location=singapore&jobType=full-time"
```

Without a keyword, jobs are sorted newest first.

### Errors

Errors are JSON: `{ "message": "...", "details": [{ "field", "message" }] }` (`details` only for validation errors).

| Status | Meaning |
| --- | --- |
| 400 | Validation failed (see `details`), or an invalid id |
| 401 | Not logged in, token invalid/expired, or wrong email/password |
| 403 | Logged in, but not allowed: wrong role, or not the owner |
| 404 | Route or resource not found |
| 409 | Conflict: email already registered, or already applied |
| 413 | Resume file larger than 5 MB |
| 429 | Too many login/register attempts (per IP per 15 minutes: 20 in production, 100 in development) |

## Design decisions

- **Mass-assignment protection:** request data passes through express-validator, and only validated fields reach controllers, so clients can never set fields like `passwordHash`, `role` (after registration) or `postedBy`.
- **Same error for a wrong password and an unknown email:** login doesn't reveal which emails are registered.
- **PDF uploads are checked three times:** one file only, at most 5 MB, `.pdf` with type `application/pdf`; then the file's first bytes must be the PDF signature `%PDF-`, so a renamed text file is rejected.
- **GridFS instead of the server's disk:** files survive restarts and redeploys (Render wipes the local disk on every deploy), need no extra cloud account, and are never public. Every download goes through an access-checked endpoint with `Cache-Control: private, no-store`. Swapping in S3 or Cloudinary would only change `src/services/fileStorage.js`.
- **No orphaned data:** a file is stored only after every check passes, and is removed again if saving the application fails. Deleting a job deletes its applications and their files.
- **Each application keeps its own copy of the resume**, so later profile changes never alter what a recruiter received. "Apply with profile resume" copies the file.
- **Production behaviour:** the app refuses to start with missing settings or a short JWT secret, hides internal error details, uses `trust proxy` for real client IPs behind Render's proxy (needed by the rate limiter), and shuts down gracefully on `SIGTERM` during redeploys.

## Testing

```bash
npm test                # 108 tests, about 10 seconds
npm run test:coverage   # plus a coverage report
```

- **Integration tests** (`tests/*.test.js`) call the real Express app through Supertest, covering routing, middleware, validation, controllers and MongoDB together. They cover auth, job CRUD with ownership rules, search/filters/pagination, the whole apply flow (uploads, duplicates, concurrent requests, status changes, resume downloads, no leftover files) and profiles.
- **Unit tests** (`tests/unit/`) cover helpers, the role middleware, the error handler and config validation.
- **Isolated database:** `mongodb-memory-server` starts a throwaway MongoDB for the run (the binary is downloaded once, then cached). Each Jest worker gets its own database and every test starts empty. No `.env` file or local MongoDB is needed.
- **Coverage:** about 98% of statements and 90% of branches in `src/`; `test:coverage` fails below 90% (statements, lines, functions) or 80% (branches).
- **CI:** GitHub Actions runs `npm run test:coverage` on every push and pull request.

The test script runs Jest with `node --experimental-vm-modules`. The MongoDB driver loads Node's `os` module with a dynamic `import()`, which Jest only supports with that flag; without it the driver can't connect inside tests.

## Deployment

The API runs as a Docker container on [Render](https://render.com) with a [MongoDB Atlas](https://www.mongodb.com/atlas) database; both have free tiers.

1. **Database (Atlas):** create a free M0 cluster and a database user with a long, letters-and-numbers password. Under Network Access, allow `0.0.0.0/0` (Render's free tier has no fixed IP, so the password protects access). Copy the driver connection string and add the database name before the `?`:
   `mongodb+srv://<user>:<password>@<cluster>.mongodb.net/jobconnect?retryWrites=true&w=majority`
2. **API (Render):** **New > Blueprint**, pick this repository. Render reads `render.yaml` and creates the `jobconnect-api` Docker web service. Enter `MONGODB_URI` and `CORS_ORIGIN` (the frontend's URL); `JWT_SECRET` is generated for you. Every push to `main` redeploys.
3. **Demo data (optional):** from your machine, `MONGODB_URI='mongodb+srv://...' npm run seed`.
4. **Check:** `https://<your-api>.onrender.com/health` returns `{"status":"ok"}`. The frontend repo has an end-to-end smoke test (`npm run smoke`) for the whole deployment.

**Notes**

- **Free tier sleep:** Render stops free services after 15 idle minutes; the next request wakes them in about a minute (the frontend shows a "waking up" notice). Atlas also pauses free clusters after a long period without use; click **Resume** in Atlas if that happens.
- **The image** is built from `node:24-slim` with production dependencies only, runs as the non-root `node` user and has a health check; tests, docs and secrets are excluded by `.dockerignore`. To run it locally: `docker build -t jobconnect-api .` then `docker run -p 5000:5000 --env-file .env jobconnect-api`.
- **A gotcha:** special characters such as `@ # $ !` in the database password break the connection string unless they are percent-encoded. A long letters-and-numbers password avoids this.

## Project structure

```
src/
  config/       env.js (settings from .env, validated), db.js (MongoDB connection)
  controllers/  request handlers: auth, jobs, applications, users
  docs/         openapi.js: the OpenAPI spec served by Swagger UI
  middleware/   auth.js (JWT), role.js (RBAC), validate.js, rateLimit.js, upload.js, error.js
  models/       Mongoose schemas: User, Job, Application
  routes/       Express routers, mounted in app.js
  services/     fileStorage.js: save/read/copy/delete files in GridFS
  utils/        ApiError, JWT helpers, constants, escapeRegex, filename, sendPdf
  validators/   express-validator rules (common.js: shared rules)
  app.js        builds the Express app (no network port, so tests can use it directly)
  server.js     connects to MongoDB, then starts listening
scripts/        seed.js (demo data), samplePdf.js (demo resumes)
tests/          integration tests, unit/, setup/ (in-memory MongoDB), helpers.js
Dockerfile      production container image
render.yaml     Render Blueprint
```

## Possible improvements

- **Sessions:** refresh tokens with short-lived access tokens (or httpOnly cookies) instead of one 1-day JWT, plus token revocation on logout.
- **Accounts:** email verification and password reset.
- **Notifications:** email a job seeker when their application status changes.
- **Scale:** a shared rate-limit store (Redis) for multiple API instances; Atlas Search for typo-tolerant, partial-word search; S3 for large file volumes.
- **Lists:** pagination for application lists (currently returned in full; fine at demo scale).
