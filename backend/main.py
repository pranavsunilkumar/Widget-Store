from fastapi import FastAPI, Depends, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import OAuth2PasswordBearer
from sqlalchemy import text
from sqlalchemy.orm import Session
from typing import List, Optional
import base64
import binascii
import os
from datetime import datetime, timedelta
from jose import JWTError, jwt
from passlib.context import CryptContext
from dotenv import load_dotenv

from database import get_db, engine
import models
import schemas
import crud
import sync_logic

# Load environment variables
load_dotenv()

# Create database tables (new tables only; existing tables are not altered)
models.Base.metadata.create_all(bind=engine)


def _migrate_users() -> None:
    """Adds the profile columns to a `users` table created before they existed.

    create_all() never alters an existing table, so this is done by hand.
    `IF NOT EXISTS` makes it safe to run on every start. Fresh databases (and
    the SQLite test database) already get the columns from create_all().
    """
    if engine.dialect.name != "postgresql":
        return
    columns = {"phone": "VARCHAR", "dob": "DATE", "bio": "VARCHAR", "avatar": "TEXT"}
    with engine.begin() as conn:
        for name, sql_type in columns.items():
            conn.execute(text(f"ALTER TABLE users ADD COLUMN IF NOT EXISTS {name} {sql_type}"))


_migrate_users()


def _migrate_sync() -> None:
    """Brings the sync_* tables created by sync v1 up to v2 (PostgreSQL only).

    Existing rows count as last edited when they were created, and are stamped
    with the current server time so devices that pull from scratch receive them.
    Every statement is idempotent; running this on each start is safe.
    """
    if engine.dialect.name != "postgresql":
        return
    columns = {
        "sync_notebooks": [
            "theme VARCHAR NOT NULL DEFAULT 'clean_light'",
            "texture VARCHAR NOT NULL DEFAULT 'plain'",
            "cover_type VARCHAR NOT NULL DEFAULT 'none'",
            "cover_ref TEXT",
            "updated_at BIGINT NOT NULL DEFAULT 0",
            "server_ts BIGINT NOT NULL DEFAULT 0",
        ],
        "sync_notes": [
            "captured_via VARCHAR NOT NULL DEFAULT 'share'",
            "session_id VARCHAR",
            "content_hash VARCHAR",
            "summary_status VARCHAR NOT NULL DEFAULT 'done'",
            "included_in_notes BOOLEAN NOT NULL DEFAULT TRUE",
            "copied_at BIGINT",
            "updated_at BIGINT NOT NULL DEFAULT 0",
            "server_ts BIGINT NOT NULL DEFAULT 0",
        ],
        "sync_widgets": ["server_ts BIGINT NOT NULL DEFAULT 0"],
    }
    with engine.begin() as conn:
        for table, cols in columns.items():
            for col in cols:
                conn.execute(text(f"ALTER TABLE {table} ADD COLUMN IF NOT EXISTS {col}"))
            conn.execute(text(f"CREATE INDEX IF NOT EXISTS ix_{table}_server_ts ON {table} (server_ts)"))
        conn.execute(text("UPDATE sync_notebooks SET updated_at = created_at WHERE updated_at = 0"))
        conn.execute(text("UPDATE sync_notes SET updated_at = created_at WHERE updated_at = 0"))
        now = sync_logic.now_ms()
        for table in columns:
            conn.execute(text(f"UPDATE {table} SET server_ts = :now WHERE server_ts = 0"), {"now": now})


_migrate_sync()

# Initialize FastAPI app
app = FastAPI(
    title="Widget Marketplace API",
    description="Backend API for Android Widget Marketplace & Overlay Platform",
    version="1.0.0"
)

# CORS middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # In production, restrict to specific origins
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Security Configuration
SECRET_KEY = os.getenv("SECRET_KEY", "your-secret-key-change-in-production")
ALGORITHM = "HS256"
# Long-lived because the app has no refresh-token flow yet; the user would
# otherwise be logged out of sync after 30 minutes.
ACCESS_TOKEN_EXPIRE_MINUTES = int(os.getenv("ACCESS_TOKEN_EXPIRE_MINUTES", 60 * 24 * 7))

# Password hashing
pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/api/auth/login")

# Helper functions for authentication
def verify_password(plain_password: str, hashed_password: str):
    return pwd_context.verify(plain_password, hashed_password)

def get_password_hash(password: str):
    return pwd_context.hash(password)

def create_access_token(data: dict, expires_delta: timedelta = None):
    to_encode = data.copy()
    if expires_delta:
        expire = datetime.utcnow() + expires_delta
    else:
        expire = datetime.utcnow() + timedelta(minutes=15)
    to_encode.update({"exp": expire})
    encoded_jwt = jwt.encode(to_encode, SECRET_KEY, algorithm=ALGORITHM)
    return encoded_jwt

def get_current_user(token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Could not validate credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        email: str = payload.get("sub")
        if email is None:
            raise credentials_exception
        token_data = schemas.TokenData(username=email)
    except JWTError:
        raise credentials_exception
    user = crud.get_user_by_email(db, email=token_data.username)
    if user is None:
        raise credentials_exception
    return user

@app.get("/")
async def root():
    return {"message": "Widget Marketplace API", "version": "1.0.0"}

@app.get("/health")
async def health_check():
    return {"status": "healthy"}

# User endpoints
@app.post("/users/", response_model=schemas.User)
def create_user(user: schemas.UserCreate, db: Session = Depends(get_db)):
    db_user = crud.get_user_by_email(db, email=user.email)
    if db_user:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Email already registered"
        )
    return crud.create_user(db=db, user=user)

@app.get("/users/{user_id}", response_model=schemas.User)
def read_user(user_id: int, db: Session = Depends(get_db)):
    db_user = crud.get_user(db, user_id=user_id)
    if db_user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="User not found"
        )
    return db_user

# Widget listing endpoints
@app.get("/listings/", response_model=List[schemas.WidgetListing])
def read_listings(
    skip: int = 0, 
    limit: int = 100,
    category: Optional[str] = None,
    db: Session = Depends(get_db)
):
    listings = crud.get_listings(db, skip=skip, limit=limit, category=category)
    return listings

@app.post("/listings/", response_model=schemas.WidgetListing)
def create_listing(
    listing: schemas.WidgetListingCreate,
    db: Session = Depends(get_db)
):
    return crud.create_listing(db=db, listing=listing)

@app.get("/listings/{listing_id}", response_model=schemas.WidgetListing)
def read_listing(listing_id: int, db: Session = Depends(get_db)):
    db_listing = crud.get_listing(db, listing_id=listing_id)
    if db_listing is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Listing not found"
        )
    return db_listing

@app.put("/listings/{listing_id}", response_model=schemas.WidgetListing)
def update_listing(
    listing_id: int,
    listing: schemas.WidgetListingUpdate,
    db: Session = Depends(get_db)
):
    db_listing = crud.update_listing(db, listing_id=listing_id, listing=listing)
    if db_listing is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Listing not found"
        )
    return db_listing

@app.delete("/listings/{listing_id}")
def delete_listing(listing_id: int, db: Session = Depends(get_db)):
    success = crud.delete_listing(db, listing_id=listing_id)
    if not success:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Listing not found"
        )
    return {"message": "Listing deleted successfully"}

# User favorites
@app.post("/users/{user_id}/favorites/{listing_id}")
def add_favorite(
    user_id: int,
    listing_id: int,
    db: Session = Depends(get_db)
):
    return crud.add_user_favorite(db, user_id=user_id, listing_id=listing_id)

@app.delete("/users/{user_id}/favorites/{listing_id}")
def remove_favorite(
    user_id: int,
    listing_id: int,
    db: Session = Depends(get_db)
):
    success = crud.remove_user_favorite(db, user_id=user_id, listing_id=listing_id)
    if not success:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Favorite not found"
        )
    return {"message": "Favorite removed successfully"}

@app.get("/users/{user_id}/favorites/", response_model=List[schemas.WidgetListing])
def get_favorites(user_id: int, db: Session = Depends(get_db)):
    return crud.get_user_favorites(db, user_id=user_id)

# Authentication endpoints
@app.post("/api/auth/login", response_model=schemas.Token)
def login_for_access_token(form_data: schemas.LoginRequest, db: Session = Depends(get_db)):
    user = crud.get_user_by_email(db, email=form_data.email)
    if not user or not verify_password(form_data.password, user.hashed_password):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    access_token = create_access_token(
        data={"sub": user.email}, expires_delta=timedelta(minutes=ACCESS_TOKEN_EXPIRE_MINUTES)
    )
    return {"access_token": access_token, "token_type": "bearer"}

@app.post("/api/auth/register", response_model=schemas.Token)
def register_user(register_data: schemas.RegisterRequest, db: Session = Depends(get_db)):
    if crud.get_user_by_email(db, email=register_data.email):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Email already registered"
        )

    db_user = models.User(
        email=register_data.email,
        name=register_data.name,
        hashed_password=get_password_hash(register_data.password)
    )
    db.add(db_user)
    db.commit()
    db.refresh(db_user)

    access_token = create_access_token(
        data={"sub": db_user.email}, expires_delta=timedelta(minutes=ACCESS_TOKEN_EXPIRE_MINUTES)
    )
    return {"access_token": access_token, "token_type": "bearer"}

# Profile endpoints
@app.get("/api/me", response_model=schemas.User)
def read_users_me(current_user: models.User = Depends(get_current_user)):
    return current_user

@app.put("/api/me", response_model=schemas.User)
def update_profile(
    profile: schemas.ProfileUpdate,
    current_user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db)
):
    if profile.avatar:
        try:
            base64.b64decode(profile.avatar, validate=True)
        except (binascii.Error, ValueError):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="Avatar must be base64-encoded image data"
            )

    current_user.name = profile.name
    current_user.phone = (profile.phone or "").strip() or None
    current_user.dob = profile.dob
    current_user.bio = (profile.bio or "").strip() or None
    current_user.avatar = profile.avatar or None
    db.commit()
    db.refresh(current_user)
    return current_user


# Sync endpoints (v2). Plain `def` so FastAPI runs the blocking DB work in a thread.
@app.post("/api/sync/push")
def sync_push(
    payload: schemas.SyncPayload,
    current_user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db)
):
    """Merges the app's changes into the user's cloud copy (newest edit wins).

    One transaction: if anything fails, nothing from this push is stored.
    """
    try:
        stats = sync_logic.apply_push(db, current_user.id, payload)
        db.commit()
    except Exception:
        db.rollback()
        raise
    return {"status": "success", **stats}

@app.get("/api/sync/pull", response_model=schemas.SyncPullResponse)
def sync_pull(
    since: int = 0,
    current_user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db)
):
    """Changes stored on the server at or after `since` (the previous cursor)."""
    return sync_logic.build_pull(db, current_user.id, max(since, 0))
